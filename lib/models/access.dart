/// Roles and per-user access (locked preview
/// `permissions_rbac_ubac_preview.html`).
///
/// Effective access = admin → everything; otherwise the user's own setting,
/// else the role's, else no.
library;

import 'dart:convert';

enum AccessLevel {
  allow('Allow'),
  ask('Ask manager'),
  deny('No');

  const AccessLevel(this.label);
  final String label;

  static AccessLevel? fromWire(Object? v) {
    for (final l in AccessLevel.values) {
      if (l.name == v) return l;
    }
    return null;
  }
}

class AccessAction {
  const AccessAction(this.key, this.label, {this.canAsk = false});
  final String key;
  final String label;

  /// Whether "Ask manager" can be chosen for this action.
  final bool canAsk;
}

class AccessScreen {
  const AccessScreen(this.group, this.name, this.actions);
  final String group;
  final String name;

  /// The first action is always "open the screen".
  final List<AccessAction> actions;

  String get viewKey => actions.first.key;
}

const List<AccessScreen> kAccessScreens = [
  AccessScreen('BILLING', 'Dashboard', [
    AccessAction('dash.view', 'Open screen'),
    AccessAction('dash.money', 'See sales, till & payment amounts'),
  ]),
  AccessScreen('BILLING', 'POS Terminal', [
    AccessAction('pos.view', 'Open screen'),
    AccessAction('pos.bill', 'Create & print bill'),
    AccessAction('pos.discount', 'Give discount', canAsk: true),
    AccessAction(
      'pos.itemClose',
      'Close / reopen items for session',
      canAsk: true,
    ),
  ]),
  AccessScreen('BILLING', 'Tables & KOT', [
    AccessAction('tab.view', 'Open screen'),
    AccessAction('tab.kot', 'Take order / send KOT'),
    AccessAction('tab.cover', 'Add or remove a cover'),
    AccessAction('tab.merge', 'Merge / split tables'),
    AccessAction('tab.cancelItem', 'Reduce / cancel sent items', canAsk: true),
    AccessAction(
      'tab.cancelPrinted',
      'Cancel items after bill is printed',
      canAsk: true,
    ),
    AccessAction('tab.waiter', 'Change table waiter'),
    AccessAction('tab.prebill', 'Print bill only'),
    AccessAction('tab.settle', 'Settle (take payment)'),
    AccessAction('tab.discount', 'Give discount'),
    AccessAction('tab.discountMax', 'Discount above the limit', canAsk: true),
    AccessAction('tab.reprint', 'Reprint bill', canAsk: true),
  ]),
  AccessScreen('BILLING', 'Cash Counter', [
    AccessAction('cc.view', 'Open Cash Counter screen'),
    AccessAction('cc.settle', 'Settle table & running bills'),
    AccessAction('cc.merge', 'Merge tables / covers', canAsk: true),
    AccessAction('cc.takeaway', 'Create takeaway (collect first & KOT)'),
    AccessAction('cc.packHandover', 'Mark takeaway packed & hand over'),
    AccessAction('cc.pullRunning', 'Print pre-bill / pull running table'),
    AccessAction('cc.discount', 'Give discount at counter', canAsk: true),
    AccessAction('cc.hold', 'Move bill to Hold / Credit', canAsk: true),
    AccessAction('cc.compVoid', 'Mark Complimentary or Void bill', canAsk: true),
    AccessAction('cc.reprint', 'Reprint bill / takeaway slip', canAsk: true),
    AccessAction('cc.cashMovement', 'Cash In/Out & Shift summary', canAsk: true),
    AccessAction(
      'cc.itemClose',
      'Close / reopen items for session',
      canAsk: true,
    ),
  ]),
  AccessScreen('BILLING', 'Kitchen Monitor', [
    AccessAction('kit.view', 'Open screen'),
    AccessAction('kit.status', 'Change item / ticket status'),
  ]),
  AccessScreen('BILLING', 'Bills & History', [
    AccessAction('bill.view', 'Open screen'),
    AccessAction('bill.edit', 'Edit a bill', canAsk: true),
    AccessAction('bill.cancel', 'Cancel a bill', canAsk: true),
    AccessAction('bill.print', 'Print / download a bill'),
  ]),
  AccessScreen('BILLING', 'Reports', [
    AccessAction('rep.view', 'View reports'),
    AccessAction('rep.export', 'Print / Excel export'),
  ]),
  AccessScreen('ADMIN', 'Company Master', [
    AccessAction('com.view', 'View'),
    AccessAction('com.edit', 'Edit company details'),
  ]),
  AccessScreen('ADMIN', 'Settings', [
    AccessAction('set.view', 'View'),
    AccessAction('set.numbers', 'Change bill & KOT numbers'),
    AccessAction('set.tax', 'Change tax & other settings'),
    AccessAction('set.server', 'Change server'),
  ]),
  AccessScreen('ADMIN', 'Printing', [
    AccessAction('prn.view', 'View'),
    AccessAction('prn.printer', 'Add / remove printers'),
    AccessAction('prn.layout', 'Change KOT routing & layout'),
  ]),
  AccessScreen('ADMIN', 'User Master', [
    AccessAction('usr.view', 'View users'),
    AccessAction('usr.edit', 'Add / edit users'),
    AccessAction('usr.access', 'Change roles & access'),
    AccessAction('usr.logout', 'Force logout'),
  ]),
  AccessScreen('ADMIN', 'Table Master', [
    AccessAction('tm.view', 'View'),
    AccessAction('tm.edit', 'Add / edit tables'),
    AccessAction('tm.alloc', 'Allocate waiters'),
  ]),
  AccessScreen('ADMIN', 'Categories & Sections', [
    AccessAction('cat.view', 'View'),
    AccessAction('cat.edit', 'Add / rename / hide / reorder'),
  ]),
  AccessScreen('ADMIN', 'Menu Timings', [
    AccessAction('mt.view', 'View'),
    AccessAction('mt.edit', 'Add / edit timings'),
  ]),
  AccessScreen('ADMIN', 'Buffet Master', [
    AccessAction('buf.view', 'View'),
    AccessAction('buf.edit', 'Add / edit buffet sessions'),
  ]),
  AccessScreen('ADMIN', 'Item Group & Item Variant', [
    AccessAction('itm.view', 'View'),
    AccessAction('itm.edit', 'Add / edit items'),
    AccessAction('itm.price', 'Change price'),
    AccessAction('itm.delete', 'Delete items'),
  ]),
  AccessScreen('ADMIN', 'Stock & Inventory', [
    AccessAction('stk.view', 'View stock'),
    AccessAction('stk.material', 'Add / edit / delete materials'),
    AccessAction('stk.grn', 'Stock in (GRN)'),
    AccessAction('stk.waste', 'Log waste'),
    AccessAction('stk.count', 'Day-end count & shift handover'),
    AccessAction('stk.recipe', 'Edit recipes'),
  ]),
  AccessScreen('ADMIN', 'Employees & Payroll', [
    AccessAction('hr.view', 'Open Employees, Attendance & Ledger'),
    AccessAction('hr.kiosk', 'Use Top-Bar Check-In / Check-Out kiosk'),
    AccessAction('hr.edit', 'Add / edit employees, KYC & salary'),
    AccessAction('hr.ledger', 'Give advances, bonuses & settle payroll'),
    AccessAction('hr.settings', 'Change HR & payroll automation controls'),
  ]),
];

final Map<String, AccessAction> _actions = {
  for (final s in kAccessScreens)
    for (final a in s.actions) a.key: a,
};

AccessAction? accessAction(String key) => _actions[key];

/// Every key starting with one of [areas] (e.g. `pos`).
Iterable<String> _area(List<String> areas) =>
    _actions.keys.where((k) => areas.contains(k.split('.').first));

Map<String, AccessLevel> _levels(
  Iterable<String> allow, [
  Iterable<String> ask = const [],
]) => {
  for (final k in allow) k: AccessLevel.allow,
  for (final k in ask) k: AccessLevel.ask,
};

class AccessRole {
  const AccessRole({
    required this.key,
    required this.name,
    required this.baseRole,
    required this.levels,
    this.note = '',
  });

  final String key;
  final String name;
  final String note;

  /// Required by the `access_role` table. A custom role takes nothing from it:
  /// new ones store [kCustomRolePlaceholder].
  final String baseRole;
  final Map<String, AccessLevel> levels;

  bool get isAdmin => key == 'admin';

  /// Made by the restaurant, so it stands alone from the built-in roles.
  bool get isCustom => !isBuiltInRole(key);

  AccessRole withLevel(String action, AccessLevel level) => AccessRole(
    key: key,
    name: name,
    note: note,
    baseRole: baseRole,
    levels: {...levels, action: level},
  );

  factory AccessRole.fromRow(Map<String, dynamic> row) => AccessRole(
    key: row['role_key'] as String,
    name: row['role_name'] as String? ?? row['role_key'] as String,
    note: row['note'] as String? ?? '',
    baseRole: row['base_role'] as String? ?? 'staff',
    levels: levelsFrom(row['permissions']),
  );

  Map<String, dynamic> toRow(String companyId) => {
    'company_id': companyId,
    'role_key': key,
    'role_name': name,
    'note': note,
    'base_role': baseRole,
    'permissions': levelsToJson(levels),
  };
}

/// Reads a stored `{action: level}` value (a map, or JSON text).
Map<String, AccessLevel> levelsFrom(Object? stored) {
  Object? value = stored;
  if (value is String) {
    try {
      value = jsonDecode(value);
    } on FormatException {
      return const {};
    }
  }
  if (value is! Map) return const {};
  return {
    for (final e in value.entries)
      if (AccessLevel.fromWire(e.value) case final level?)
        e.key.toString(): level,
  };
}

Map<String, String> levelsToJson(Map<String, AccessLevel> levels) => {
  for (final e in levels.entries) e.key: e.value.name,
};

/// The roles every restaurant starts with. Saving a role of the same key
/// replaces it.
final List<AccessRole> kBuiltInRoles = [
  AccessRole(
    key: 'admin',
    name: 'Admin',
    note: 'Everything. Cannot be changed.',
    baseRole: 'admin',
    levels: _levels(_actions.keys),
  ),
  AccessRole(
    key: 'manager',
    name: 'Manager',
    note: 'Runs the floor and the menu',
    baseRole: 'manager',
    levels: _levels([
      ..._area(['dash', 'pos', 'tab', 'cc', 'kit', 'bill', 'rep', 'tm', 'cat', 'mt', 'buf', 'itm', 'stk']),
      'hr.view',
      'hr.kiosk',
      'hr.edit',
      'hr.ledger',
    ]),
  ),
  AccessRole(
    key: 'cashier',
    name: 'Cashier',
    note: 'Billing counter',
    baseRole: 'cashier',
    levels: _levels(
      [
        ..._area(['pos']),
        'tab.view',
        'tab.kot',
        'tab.cover',
        'tab.merge',
        'tab.waiter',
        'tab.prebill',
        'tab.settle',
        'tab.discount',
        'tab.reprint',
        'cc.view',
        'cc.settle',
        'cc.merge',
        'cc.takeaway',
        'cc.packHandover',
        'cc.pullRunning',
        'cc.discount',
        'cc.reprint',
        'cc.cashMovement',
        'cc.itemClose',
        'kit.view',
        'bill.view',
        'bill.print',
        'rep.view',
        'hr.kiosk',
      ],
      ['tab.cancelItem', 'tab.discountMax', 'bill.cancel', 'cc.hold', 'cc.compVoid'],
    ),
  ),
  AccessRole(
    key: 'waiter',
    name: 'Waiter',
    note: 'Takes orders',
    baseRole: 'waiter',
    levels: _levels(['tab.view', 'tab.kot', 'tab.cover', 'tab.merge', 'tab.prebill']),
  ),
  AccessRole(
    key: 'kitchen',
    name: 'Kitchen',
    note: 'Kitchen display only',
    baseRole: 'kitchen',
    levels: _levels(_area(['kit'])),
  ),
];

bool isBuiltInRole(String key) => kBuiltInRoles.any((r) => r.key == key);

/// What `user_role` holds for a user on a custom role, because the database
/// only accepts built-in names there. The role itself is in `user_access`;
/// this is never used for that user's access or shown as their role. Kitchen
/// because an older app version that does not know the role falls back to it,
/// and it can do the least.
const String kCustomRolePlaceholder = 'kitchen';

const String kRoleNotAvailable = 'Role not available';

/// The role a user is really on: their assigned role, else the built-in one
/// stored on them.
String effectiveRoleKey(String userRole, String? roleKey) {
  final base = userRole.toLowerCase();
  return base == 'admin' ? base : roleKey ?? base;
}

/// The name to show for a user's role.
String roleNameFor({
  required String userRole,
  required String? roleKey,
  required Iterable<AccessRole> roles,
}) {
  final key = effectiveRoleKey(userRole, roleKey);
  for (final r in mergeRoles(roles)) {
    if (r.key == key) return r.name;
  }
  return roleKey == null ? _capitalised(key) : kRoleNotAvailable;
}

String _capitalised(String s) =>
    s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1).toLowerCase()}';

/// Built-in roles with the saved ones laid over them; custom roles follow.
List<AccessRole> mergeRoles(Iterable<AccessRole> saved) {
  final byKey = {for (final r in kBuiltInRoles) r.key: r};
  for (final r in saved) {
    if (!r.isAdmin) byKey[r.key] = r;
  }
  return List.unmodifiable(byKey.values);
}

/// What the signed-in user may do.
class Access {
  const Access(
    this._levels, {
    this.isAdmin = false,
    this.roleKey,
    this.roleName,
    this.roleMissing = false,
  });

  static const Access admin = Access(
    {},
    isAdmin: true,
    roleKey: 'admin',
    roleName: 'Admin',
  );

  /// The user's role could not be found or read. They get no access rather
  /// than another role's.
  static const Access unavailable = Access({}, roleMissing: true);

  final bool isAdmin;
  final String? roleKey;
  final String? roleName;
  final bool roleMissing;
  final Map<String, AccessLevel> _levels;

  AccessLevel level(String key) =>
      isAdmin ? AccessLevel.allow : _levels[key] ?? AccessLevel.deny;

  bool get isCustomRole => switch (roleKey) {
    final key? => !isBuiltInRole(key),
    null => false,
  };

  /// The role name to show for this user, whose stored role is [userRole].
  String roleLabel(String userRole) => roleMissing
      ? kRoleNotAvailable
      : roleName ?? _capitalised(userRole);

  /// The action is available (possibly after a manager approves).
  bool can(String key) => level(key) != AccessLevel.deny;

  /// The action needs nobody's approval.
  bool allows(String key) => level(key) == AccessLevel.allow;

  /// Whether Bill can lead anywhere on a table. The main system can print a
  /// bill or settle it; an own device only settles.
  bool canBillTable({required bool mainSystem}) =>
      can('tab.settle') || (mainSystem && can('tab.prebill'));

  factory Access.fromJson(Map<String, dynamic> json) => Access(
    levelsFrom(json['levels']),
    isAdmin: json['admin'] == true,
    roleKey: json['role_key'] as String?,
    roleName: json['role_name'] as String?,
    roleMissing: json['role_missing'] == true,
  );

  Map<String, dynamic> toJson() => {
    'admin': isAdmin,
    'role_key': roleKey,
    'role_name': roleName,
    'role_missing': roleMissing,
    'levels': levelsToJson(_levels),
  };
}

/// What a user may do. An assigned role ([roleKey]) is used alone: if it no
/// longer exists the user has no access, never the access of [userRole].
Access resolveAccess({
  required String userRole,
  String? roleKey,
  Map<String, AccessLevel> overrides = const {},
  Iterable<AccessRole> roles = const [],
}) {
  final key = effectiveRoleKey(userRole, roleKey);
  if (userRole.toLowerCase() == 'admin') return Access.admin;
  final all = {for (final r in mergeRoles(roles)) r.key: r};
  final role = all[key];
  if (role == null && roleKey != null) return Access.unavailable;
  return Access(
    {...?role?.levels, ...overrides},
    roleKey: role?.key,
    roleName: role?.name,
  );
}

/// Why [actor] may not edit this user, or null. Only an admin may change an
/// admin account or make someone an admin.
String? userEditBlock(Access actor, {String? targetRole, String? newRole}) =>
    !actor.isAdmin &&
        (targetRole?.toLowerCase() == 'admin' ||
            newRole?.toLowerCase() == 'admin')
    ? 'Only an admin can change an admin account.'
    : null;

/// A stored key for a new role named [name], different from [taken].
String newRoleKey(String name, Set<String> taken) {
  var slug = name
      .toLowerCase()
      .replaceAll(RegExp('[^a-z0-9]+'), '_')
      .replaceAll(RegExp(r'^_+|_+$'), '');
  if (slug.isEmpty) slug = 'role';
  if (slug.length > 30) slug = slug.substring(0, 30);
  var key = slug;
  for (var i = 2; taken.contains(key); i++) {
    key = '${slug}_$i';
  }
  return key;
}
