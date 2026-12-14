import 'dart:convert';

import 'package:cafe/core/access/access_store.dart';
import 'package:cafe/core/backend/backend.dart';
import 'package:cafe/core/backend/pos_backend.dart';
import 'package:cafe/core/utils/api_helper.dart';
import 'package:cafe/features/admin/presentation/user_master_screen.dart';
import 'package:cafe/models/access.dart';
import 'package:cafe/models/models.dart';
import 'package:cafe/providers/providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Users and access rows in memory; [log] keeps the order of writes.
class _FakeBackend implements PosBackend {
  final List<String> log = [];
  Map<String, dynamic>? savedUser;
  bool accessFails = false;
  bool noRolesFeature = false;
  final Map<String, Map<String, dynamic>> access = {
    'u2': {'user_id': 'u2', 'role_key': 'captain', 'overrides': {}},
    'u3': {'user_id': 'u3', 'role_key': 'gone', 'overrides': {}},
  };

  @override
  Future<List<Map<String, dynamic>>> getUsersForCompany(String c) async => [
    _row('u1', 'Arun', 'waiter', isWaiter: true),
    _row('u2', 'Meena', 'waiter', isWaiter: true),
    _row('u3', 'Ravi', 'cashier'),
  ];

  @override
  Future<List<Map<String, dynamic>>> getAccessRoles(String c) async {
    return [
      {
        'role_key': 'captain',
        'role_name': 'Floor Captain',
        'base_role': 'waiter',
        'permissions': {'bill.view': 'allow'},
      },
    ];
  }

  @override
  Future<Map<String, dynamic>?> getUserAccess(String userId) async {
    if (accessFails) throw Exception('timeout');
    return access[userId];
  }

  @override
  Future<List<Map<String, dynamic>>> getUserAccessRows(
    List<String> ids,
  ) async {
    if (noRolesFeature) {
      throw ApiException(ApiErrorType.clientError, 'No route', code: '404');
    }
    return [for (final id in ids) ?access[id]];
  }

  @override
  Future<void> saveUserAccess({
    required String userId,
    required String? roleKey,
    required Map<String, String> overrides,
  }) async {
    log.add('access:$roleKey');
    access[userId] = {
      'user_id': userId,
      'role_key': roleKey,
      'overrides': overrides,
    };
  }

  @override
  dynamic noSuchMethod(Invocation call) {
    if (call.memberName == #upsertUserWithPermissions) {
      savedUser =
          call.namedArguments[#userData] as Map<String, dynamic>;
      log.add('user:${savedUser!['user_role']}');
      return Future<void>.value();
    }
    return Future.value(null);
  }
}

Map<String, dynamic> _row(
  String id,
  String name,
  String role, {
  bool isWaiter = false,
}) => {
  'id': id,
  'company_id': 'c1',
  'user_role': role,
  'user_name': name,
  'employee_code': id.toUpperCase(),
  'username': name.toLowerCase(),
  'is_waiter': isWaiter,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;
  late _FakeBackend be;

  setUp(() {
    be = _FakeBackend();
    Backend.use(be);
  });

  group('User Master', () {
    Future<void> pump(WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({
        'user_session': jsonEncode(_row('boss', 'Boss', 'admin')),
      });
      tester.view.physicalSize = const Size(1440, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final container = ProviderContainer(
        overrides: [currentAccessProvider.overrideWithValue(Access.admin)],
      );
      addTearDown(container.dispose);
      container.read(authStateProvider);
      await tester.pump();
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: UserMasterScreen(hasNetworkCheck: () async => true),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> edit(WidgetTester tester, String name) async {
      await tester.tap(find.text(name).first);
      await tester.pumpAndSettle();
    }

    Future<void> save(WidgetTester tester) async {
      await tester.tap(find.text('Save user'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
    }

    Switch waiterSwitch(WidgetTester tester) =>
        tester.widgetList<Switch>(find.byType(Switch)).first;

    testWidgets('the list shows each user\'s own role', (tester) async {
      await pump(tester);
      expect(find.text('Floor Captain'), findsOneWidget);
      expect(find.text(kRoleNotAvailable), findsOneWidget);
      expect(find.text('Floor Captain · 1'), findsOneWidget);
      expect(find.text('Waiter · 1'), findsOneWidget);
    });

    testWidgets('a waiter moved to a custom role stays a waiter', (
      tester,
    ) async {
      await pump(tester);
      await edit(tester, 'Arun');
      await tester.tap(find.text('Floor Captain').last);
      await tester.pump();
      await save(tester);
      expect(be.log, ['access:captain', 'user:$kCustomRolePlaceholder']);
      expect(be.savedUser!['is_waiter'], isTrue);
    });

    testWidgets('"Is waiter" can be turned off on a custom role', (
      tester,
    ) async {
      await pump(tester);
      await edit(tester, 'Meena');
      waiterSwitch(tester).onChanged!(false);
      await tester.pump();
      await save(tester);
      expect(be.savedUser!['is_waiter'], isFalse);
      expect(
        UserProfile.fromJson(be.savedUser!).canBeAllocatedAsWaiter,
        isFalse,
      );
      expect(be.log, ['user:$kCustomRolePlaceholder']);
    });

    testWidgets('leaving a custom role changes the stored role first', (
      tester,
    ) async {
      await pump(tester);
      await edit(tester, 'Meena');
      await tester.tap(find.text('Cashier').last);
      await tester.pump();
      await save(tester);
      expect(be.log, ['user:cashier', 'access:null']);
    });

    testWidgets('saving a user whose role is gone does not give them another', (
      tester,
    ) async {
      await pump(tester);
      await edit(tester, 'Ravi');
      await save(tester);
      expect(be.access['u3']!['role_key'], 'gone');
    });

    testWidgets('a user whose role cannot be read is not opened', (
      tester,
    ) async {
      await pump(tester);
      be.accessFails = true;
      await edit(tester, 'Meena');
      expect(find.text('Save user'), findsNothing);
      await tester.pump(const Duration(seconds: 10));
    });
  });

  group('loading access', () {
    UserProfile user(String id, String role) =>
        UserProfile.fromJson(_row(id, id, role));

    test('a custom role gives only its own access', () async {
      final a = await loadAccess(user('u2', 'waiter'));
      expect(a.can('bill.view'), isTrue);
      expect(a.can('tab.view'), isFalse);
      expect(a.roleName, 'Floor Captain');
    });

    test('a deleted role gives none', () async {
      expect((await loadAccess(user('u3', 'cashier'))).roleMissing, isTrue);
    });

    test('a built-in role is unchanged', () async {
      final a = await loadAccess(user('u1', 'waiter'));
      expect(a.can('tab.kot'), isTrue);
    });

    test('with nothing saved on this device there is no access', () async {
      SharedPreferences.setMockInitialValues({
        'user_session': jsonEncode(_row('u2', 'Meena', 'waiter')),
      });
      final c = ProviderContainer();
      addTearDown(c.dispose);
      c.read(authStateProvider);
      c.read(accessProvider);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(c.read(currentAccessProvider).roleMissing, isTrue);
      expect(c.read(currentAccessProvider).can('tab.view'), isFalse);
    });

    test('role keys of a list leave out built-in users', () async {
      expect(await const AccessStore().roleKeys(['u1', 'u2']), {
        'u2': 'captain',
      });
    });

    test('a server without roles has no assigned roles', () async {
      be.noRolesFeature = true;
      expect(await const AccessStore().roleKeys(['u2']), isEmpty);
    });
  });
}
