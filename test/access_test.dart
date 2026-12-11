import 'package:cafe/models/access.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('every action key is unique', () {
    final keys = [for (final s in kAccessScreens) ...s.actions.map((a) => a.key)];
    expect(keys.toSet().length, keys.length);
  });

  group('built-in roles', () {
    Access of(String role) => resolveAccess(userRole: role);

    test('waiter and cashier cannot open Table Master or Categories', () {
      for (final role in ['waiter', 'cashier']) {
        expect(of(role).can('tm.view'), isFalse, reason: role);
        expect(of(role).can('cat.view'), isFalse, reason: role);
        expect(of(role).can('tab.view'), isTrue, reason: role);
      }
    });

    test('waiter takes orders but cannot settle or discount', () {
      final a = of('waiter');
      expect(a.can('tab.kot'), isTrue);
      expect(a.can('tab.settle'), isFalse);
      expect(a.can('tab.discount'), isFalse);
    });

    test('cashier needs a manager to cancel sent items', () {
      expect(of('cashier').level('tab.cancelItem'), AccessLevel.ask);
    });

    test('kitchen sees only the kitchen', () {
      final a = of('kitchen');
      expect(a.can('kit.view'), isTrue);
      expect(a.can('tab.view'), isFalse);
    });

    test('manager cannot change users or settings', () {
      expect(of('manager').can('usr.view'), isFalse);
      expect(of('manager').can('set.view'), isFalse);
      expect(of('manager').can('itm.price'), isTrue);
    });

    test('an unknown role gets nothing', () {
      expect(of('staff').can('pos.view'), isFalse);
    });
  });

  group('dashboard', () {
    Access of(String role) => resolveAccess(userRole: role);

    test('admin and manager open it and see money', () {
      for (final role in ['admin', 'manager']) {
        expect(of(role).can('dash.view'), isTrue, reason: role);
        expect(of(role).can('dash.money'), isTrue, reason: role);
      }
    });

    test('cashier, waiter and kitchen do not get it by default', () {
      for (final role in ['cashier', 'waiter', 'kitchen']) {
        expect(of(role).can('dash.view'), isFalse, reason: role);
        expect(of(role).can('dash.money'), isFalse, reason: role);
      }
    });

    test('one user can be given it without the money', () {
      final a = resolveAccess(
        userRole: 'cashier',
        overrides: {'dash.view': AccessLevel.allow},
      );
      expect(a.can('dash.view'), isTrue);
      expect(a.can('dash.money'), isFalse);
    });

    test('one manager can be refused', () {
      final a = resolveAccess(
        userRole: 'manager',
        overrides: {'dash.view': AccessLevel.deny},
      );
      expect(a.can('dash.view'), isFalse);
    });

    test('it is listed on the Roles & Access screen', () {
      expect(kAccessScreens.map((s) => s.name), contains('Dashboard'));
    });
  });

  group('roles and users', () {
    const cashier = AccessRole(
      key: 'cashier',
      name: 'Cashier',
      baseRole: 'cashier',
      levels: {'rep.view': AccessLevel.allow},
    );
    const captain = AccessRole(
      key: 'captain',
      name: 'Captain',
      baseRole: 'waiter',
      levels: {'tab.settle': AccessLevel.allow},
    );

    test('a saved role replaces the built-in one', () {
      final a = resolveAccess(userRole: 'cashier', roles: [cashier]);
      expect(a.can('rep.view'), isTrue);
      expect(a.can('pos.view'), isFalse);
    });

    test('a user on a custom role follows it', () {
      final a = resolveAccess(
        userRole: 'waiter',
        roleKey: 'captain',
        roles: [captain],
      );
      expect(a.can('tab.settle'), isTrue);
      expect(a.can('tab.kot'), isFalse);
    });

    test('a missing custom role falls back to the user\'s base role', () {
      final a = resolveAccess(userRole: 'waiter', roleKey: 'gone');
      expect(a.can('tab.kot'), isTrue);
    });

    test('the user\'s own setting wins over the role', () {
      final a = resolveAccess(
        userRole: 'cashier',
        overrides: {'rep.view': AccessLevel.deny, 'stk.view': AccessLevel.allow},
      );
      expect(a.can('rep.view'), isFalse);
      expect(a.can('stk.view'), isTrue);
    });

    test('admin has everything whatever is saved', () {
      final a = resolveAccess(
        userRole: 'admin',
        overrides: {'usr.view': AccessLevel.deny},
        roles: [
          const AccessRole(
            key: 'admin',
            name: 'Admin',
            baseRole: 'admin',
            levels: {},
          ),
        ],
      );
      expect(a.allows('usr.view'), isTrue);
      expect(a.allows('tab.cancelPrinted'), isTrue);
    });
  });

  group('who may edit which user', () {
    final manager = resolveAccess(userRole: 'manager');

    test('only an admin may touch an admin account', () {
      expect(userEditBlock(manager, targetRole: 'admin'), isNotNull);
      expect(userEditBlock(manager, newRole: 'admin'), isNotNull);
      expect(userEditBlock(Access.admin, targetRole: 'admin'), isNull);
    });

    test('other users can be edited', () {
      expect(userEditBlock(manager, targetRole: 'waiter'), isNull);
    });
  });

  group('saving', () {
    test('access survives the offline cache', () {
      final a = resolveAccess(userRole: 'cashier');
      final back = Access.fromJson(a.toJson());
      expect(back.level('tab.cancelItem'), AccessLevel.ask);
      expect(back.can('tm.view'), isFalse);
    });

    test('a role row reads JSON text or a map and skips bad values', () {
      final role = AccessRole.fromRow({
        'role_key': 'captain',
        'role_name': 'Captain',
        'base_role': 'waiter',
        'permissions': '{"tab.view":"allow","tab.kot":"maybe"}',
      });
      expect(role.levels, {'tab.view': AccessLevel.allow});
      expect(role.toRow('c1')['permissions'], {'tab.view': 'allow'});
    });

    test('a new role key comes from its name and does not clash', () {
      expect(newRoleKey('Floor Captain!', {'admin'}), 'floor_captain');
      expect(newRoleKey('Admin', {'admin'}), 'admin_2');
      expect(newRoleKey('  ', {'admin'}), 'role');
    });

    test('"ask manager" is only offered where it is allowed', () {
      expect(accessAction('tab.reprint')?.canAsk, isTrue);
      expect(accessAction('tab.view')?.canAsk, isFalse);
    });
  });
}
