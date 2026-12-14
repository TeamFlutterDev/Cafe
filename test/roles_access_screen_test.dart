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
  employeeCode: id.toUpperCase(),
);

class _Store implements AccessStore {
  final List<AccessRole> savedRoles = [];
  AccessRole? get savedRole => savedRoles.isEmpty ? null : savedRoles.last;
  ({String userId, String? roleKey, Map<String, AccessLevel> overrides})? saved;

  @override
  Future<List<AccessRole>> roles(String companyId) async => [...savedRoles];

  @override
  Future<({String? roleKey, Map<String, AccessLevel> overrides})> userAccess(
    String userId,
  ) async => (roleKey: null, overrides: <String, AccessLevel>{});

  @override
  Future<Map<String, String>> roleKeys(List<String> userIds) async => const {};

  @override
  Future<void> saveRole(String companyId, AccessRole role) async {
    savedRoles.removeWhere((r) => r.key == role.key);
    savedRoles.add(role);
  }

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
    Size size = const Size(1366, 768),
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
    await tester.tap(find.text(name).first);
    await tester.pumpAndSettle();
  }

  testWidgets('changing a role and saving stores it', (tester) async {
    await pump(tester);
    await tester.tap(find.byKey(const ValueKey('role-cashier')));
    await tester.pumpAndSettle();
    await openScreen(tester, 'Reports');
    await tester.tap(choice('rep.view', 'No'));
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(store.savedRole!.key, 'cashier');
    expect(store.savedRole!.levels['rep.view'], AccessLevel.deny);
  });

  testWidgets('a new role starts with no access', (tester) async {
    await pump(tester);
    await tester.tap(find.byKey(const ValueKey('role-waiter')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('+ New role'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('role-name')), 'Captain');
    await tester.tap(find.text('Create role'));
    await tester.pumpAndSettle();
    expect(store.savedRole!.key, 'captain');
    expect(store.savedRole!.baseRole, kCustomRolePlaceholder);
    expect(store.savedRole!.levels, isEmpty);
    expect(find.textContaining('Captain has no access yet'), findsOneWidget);
  });

  testWidgets('a role can start as a copy that is not linked', (tester) async {
    await pump(tester);
    await tester.tap(find.byKey(const ValueKey('role-waiter')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Copy selected'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('role-name')), 'Captain');
    await tester.tap(find.text('Create role'));
    await tester.pumpAndSettle();
    expect(store.savedRole!.levels['tab.kot'], AccessLevel.allow);

    await tester.tap(find.byKey(const ValueKey('role-waiter')));
    await tester.pumpAndSettle();
    await openScreen(tester, 'Tables & KOT');
    await tester.tap(choice('tab.kot', 'No'));
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    final saved = {for (final r in store.savedRoles) r.key: r};
    expect(saved['waiter']!.levels['tab.kot'], AccessLevel.deny);
    expect(saved['captain']!.levels['tab.kot'], AccessLevel.allow);
  });

  testWidgets('a user can be given their own setting', (tester) async {
    await pump(tester);
    await tester.tap(find.text('User access'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('user-u1')));
    await tester.pumpAndSettle();
    await openScreen(tester, 'Reports');
    await tester.tap(choice('rep.view', 'No'));
    await tester.pump();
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

  testWidgets(
    'Windows 3-pane user access live-updates "What they see" without switching tabs',
    (tester) async {
      await pump(tester);
      await tester.tap(find.text('User access'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('user-u1')));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('menu-POS Terminal')), findsOneWidget);
      expect(find.byKey(const ValueKey('menu-Table Master')), findsNothing);

      await openScreen(tester, 'Table Master');
      await tester.tap(choice('tm.view', 'Allow'));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('menu-Table Master')), findsOneWidget);
    },
  );

  testWidgets('quick presets, search filter, and overrides-only work', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.byKey(const ValueKey('role-waiter')));
    await tester.pumpAndSettle();

    // Quick preset: Allow all on Tables & KOT.
    await tester.tap(find.text('Allow all'));
    await tester.pumpAndSettle();
    expect(find.text('11/11'), findsWidgets);

    // Search filters actions across all 14 screens.
    await tester.enterText(find.byType(TextField).first, 'Excel');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('row-rep.export')), findsOneWidget);
    await tester.tap(find.byTooltip('Clear search'));
    await tester.pumpAndSettle();

    // User overrides-only filter shows customized actions across screens.
    await tester.tap(find.text('User access'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('user-u1')));
    await tester.pumpAndSettle();
    await openScreen(tester, 'Reports');
    await tester.tap(choice('rep.view', 'No'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Overrides only (1)'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('row-rep.view')), findsOneWidget);
    expect(find.byKey(const ValueKey('row-rep.export')), findsNothing);
  });

  testWidgets('compare matrix shows screens and jumps to edit', (tester) async {
    await pump(tester);
    await tester.tap(find.text('Compare matrix'));
    await tester.pumpAndSettle();
    final screenCount = kAccessScreens.length;
    final actionCount = kAccessScreens.fold<int>(
      0,
      (sum, screen) => sum + screen.actions.length,
    );
    expect(find.text('$screenCount Screens (Zero Scroll)'), findsOneWidget);
    expect(find.text('All $actionCount Actions (Audit)'), findsOneWidget);

    await tester.tap(find.text('All $actionCount Actions (Audit)'));
    await tester.pumpAndSettle();
    expect(find.text('Open screen'), findsWidgets);

    await tester.tap(find.text('$screenCount Screens (Zero Scroll)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('8/11 · 2 PIN').first);
    await tester.pumpAndSettle();
    expect(find.text('Cashier — Tables & KOT'), findsOneWidget);
    expect(find.text('Quick set:'), findsOneWidget);
  });

  testWidgets('fits narrow tablet and phone without overflow', (tester) async {
    await pump(tester, size: const Size(900, 800));
    for (final tab in ['User access', 'What they see', 'Compare matrix']) {
      await tester.tap(find.text(tab));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }

    await pump(tester, size: const Size(390, 844));
    for (final tab in ['User access', 'What they see', 'Compare matrix']) {
      await tester.tap(find.text(tab));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
    await tester.tap(find.text('What they see'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('user-u1')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('menu-POS Terminal')), findsOneWidget);
    expect(find.byKey(const ValueKey('menu-Table Master')), findsNothing);
  });
}
