import 'package:cafe/features/admin/presentation/roles_access_screen.dart';
import 'package:cafe/models/access.dart';
import 'package:cafe/models/models.dart';
import 'package:cafe/providers/providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

UserProfile _user(String id, String name, String role) => UserProfile(
  id: id,
  companyId: 'c1',
  role: role,
  fullName: name,
  employeeCode: id,
);

class _Store implements AccessStore {
  AccessRole? savedRole;
  ({String userId, String? roleKey, Map<String, AccessLevel> overrides})? saved;

  @override
  Future<List<AccessRole>> roles(String companyId) async => [
    if (savedRole != null) savedRole!,
  ];

  @override
  Future<({String? roleKey, Map<String, AccessLevel> overrides})> userAccess(
    String userId,
  ) async => (roleKey: null, overrides: <String, AccessLevel>{});

  @override
  Future<void> saveRole(String companyId, AccessRole role) async =>
      savedRole = role;

  @override
  Future<void> saveUserAccess(
    String userId,
    String? roleKey,
    Map<String, AccessLevel> overrides,
  ) async =>
      saved = (userId: userId, roleKey: roleKey, overrides: {...overrides});
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);
  late _Store store;

  Future<void> pump(
    WidgetTester tester, {
    Size size = const Size(1300, 900),
    Access access = Access.admin,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    store = _Store();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          accessStoreProvider.overrideWithValue(store),
          currentAccessProvider.overrideWithValue(access),
          companyUsersProvider.overrideWith(
            (ref, id) async => [
              _user('u1', 'Meena', 'cashier'),
              _user('u2', 'Boss', 'admin'),
            ],
          ),
        ],
        child: const MaterialApp(home: RolesAccessScreen(companyId: 'c1')),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder choice(String action, String label) => find.descendant(
    of: find.byKey(ValueKey('row-$action')),
    matching: find.widgetWithText(ChoiceChip, label),
  );

  Future<void> openScreen(WidgetTester tester, String name) async {
    await tester.ensureVisible(find.text(name));
    await tester.tap(find.text(name));
    await tester.pumpAndSettle();
  }

  testWidgets('changing a role and saving stores it', (tester) async {
    await pump(tester);
    await tester.tap(find.byKey(const ValueKey('role-cashier')));
    await tester.pumpAndSettle();
    await openScreen(tester, 'Reports');
    await tester.ensureVisible(choice('rep.view', 'No'));
    await tester.tap(choice('rep.view', 'No'));
    await tester.pump();
    await tester.ensureVisible(find.text('Save'));
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(store.savedRole!.key, 'cashier');
    expect(store.savedRole!.levels['rep.view'], AccessLevel.deny);
  });

  testWidgets('a new role copies the selected one', (tester) async {
    await pump(tester);
    await tester.tap(find.byKey(const ValueKey('role-waiter')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('New role'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('role-name')), 'Captain');
    await tester.tap(find.text('Create'));
    await tester.pumpAndSettle();
    expect(store.savedRole!.key, 'captain');
    expect(store.savedRole!.baseRole, 'waiter');
    expect(store.savedRole!.levels['tab.kot'], AccessLevel.allow);
  });

  testWidgets('a user can be given their own setting', (tester) async {
    await pump(tester);
    await tester.tap(find.text('User access'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('user-u1')));
    await tester.pumpAndSettle();
    await openScreen(tester, 'Reports');
    await tester.ensureVisible(choice('rep.view', 'No'));
    await tester.tap(choice('rep.view', 'No'));
    await tester.pump();
    await tester.ensureVisible(find.text('Save'));
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(store.saved!.userId, 'u1');
    expect(store.saved!.roleKey, isNull);
    expect(store.saved!.overrides, {'rep.view': AccessLevel.deny});
  });

  testWidgets('admin access cannot be changed', (tester) async {
    await pump(tester);
    expect(find.textContaining('Admin always has full access'), findsOneWidget);
    expect(find.text('Save'), findsNothing);
  });

  testWidgets('"What they see" lists only the screens the user can open', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.text('What they see'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('user-u1')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('menu-POS Terminal')), findsOneWidget);
    expect(find.byKey(const ValueKey('menu-Table Master')), findsNothing);
  });

  testWidgets('fits a phone', (tester) async {
    await pump(tester, size: const Size(390, 844));
    for (final tab in ['User access', 'What they see']) {
      await tester.tap(find.text(tab));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
  });
}
