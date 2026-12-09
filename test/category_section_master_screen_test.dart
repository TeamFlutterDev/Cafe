import 'package:cafe/core/backend/backend.dart';
import 'package:cafe/core/backend/pos_backend.dart';
import 'package:cafe/features/admin/presentation/category_section_master_screen.dart';
import 'package:cafe/models/access.dart';
import 'package:cafe/models/models.dart';
import 'package:cafe/providers/providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

class _FakeAuthNotifier extends AuthNotifier {
  _FakeAuthNotifier(this.user);
  final UserProfile user;

  @override
  AsyncValue<UserProfile?> build() => AsyncValue.data(user);
}

class _FakeMasterBackend implements PosBackend {
  final List<Map<String, dynamic>> savedSessions = [];

  @override
  Future<List<Map<String, dynamic>>> getItemCategories(String companyId) async =>
      [
        {
          'id': 'cat-1',
          'company_id': companyId,
          'name': 'Beverages',
          'color': '#2563EB',
          'sort_order': 1,
          'is_active': true,
        },
      ];

  @override
  Future<List<Map<String, dynamic>>> getTableSections(String companyId) async =>
      [
        {
          'id': 'sec-1',
          'company_id': companyId,
          'name': 'AC Hall',
          'sort_order': 1,
          'is_active': true,
        },
      ];

  @override
  Future<List<Map<String, dynamic>>> getItemGroups(String companyId) async =>
      const [];

  @override
  Future<List<Map<String, dynamic>>> getTables(String companyId) async =>
      const [];

  @override
  Future<List<Map<String, dynamic>>> getMenuSessions(String companyId) async =>
      [
        {
          'id': 'ms-1',
          'company_id': companyId,
          'name': 'Morning',
          'start_time': '07:00',
          'end_time': '11:30',
          'days_mask': 127,
          'color': '#D97706',
          'sort_order': 1,
          'is_active': true,
        },
      ];

  @override
  Future<List<Map<String, dynamic>>> getItemMenuSessions(
    String companyId,
  ) async => [
    {'item_id': 'item-1', 'menu_session_id': 'ms-1'},
  ];

  @override
  Future<void> saveMenuSession(Map<String, dynamic> data) async {
    savedSessions.add(data);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => Future.value(null);
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  Future<void> mountScreen(
    WidgetTester tester, {
    required _FakeMasterBackend backend,
    Access access = Access.admin,
    Size size = const Size(1280, 900),
  }) async {
    Backend.use(backend);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final user = UserProfile.fromJson({
      'id': 'u1',
      'company_id': 'c1',
      'user_role': 'admin',
      'user_name': 'Admin',
      'employee_code': 'A1',
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authStateProvider.overrideWith(() => _FakeAuthNotifier(user)),
          currentAccessProvider.overrideWithValue(access),
        ],
        child: const MaterialApp(home: CategorySectionMasterScreen()),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'renders Categories, Sections, and Menu Timings together on wide screen',
    (tester) async {
      final backend = _FakeMasterBackend();
      await mountScreen(tester, backend: backend);

      expect(find.text('Categories'), findsOneWidget);
      expect(find.text('Beverages'), findsOneWidget);
      expect(find.text('Sections'), findsOneWidget);
      expect(find.text('AC Hall'), findsOneWidget);
      expect(find.text('Menu Timings'), findsOneWidget);
      expect(find.text('A DAY AT A GLANCE'), findsOneWidget);
      expect(find.text('Morning'), findsAtLeastNWidgets(1));
      expect(find.text('1 groups'), findsOneWidget);

      // Menu Timings sits below Categories and Sections on wide layout.
      final catBottom = tester.getBottomLeft(find.text('Beverages')).dy;
      final timingsTop = tester.getTopLeft(find.text('Menu Timings')).dy;
      expect(timingsTop, greaterThan(catBottom));
    },
  );

  testWidgets('hides Menu Timings card when mt.view is denied', (tester) async {
    final backend = _FakeMasterBackend();
    const catOnly = Access(
      {'cat.view': AccessLevel.allow},
      isAdmin: false,
    );
    await mountScreen(tester, backend: backend, access: catOnly);

    expect(find.text('Categories'), findsOneWidget);
    expect(find.text('Sections'), findsOneWidget);
    expect(find.text('Menu Timings'), findsNothing);
  });

  testWidgets('can open Add timing dialog from integrated Menu Timings card', (
    tester,
  ) async {
    final backend = _FakeMasterBackend();
    await mountScreen(tester, backend: backend);

    await tester.tap(find.text('Add timing'));
    await tester.pumpAndSettle();

    expect(find.text('New timing'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField).first, 'Evening');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(backend.savedSessions, hasLength(1));
    expect(backend.savedSessions.single['name'], 'Evening');
  });
}
