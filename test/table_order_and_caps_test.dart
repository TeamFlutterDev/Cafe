import 'package:cafe/core/backend/backend.dart';
import 'package:cafe/core/backend/pos_backend.dart';
import 'package:cafe/core/utils/first_letter_caps_formatter.dart';
import 'package:cafe/features/admin/presentation/table_master_screen.dart';
import 'package:cafe/features/admin/presentation/table_order_logic.dart';
import 'package:cafe/features/admin/presentation/widgets/admin_ui.dart';
import 'package:cafe/features/auth/presentation/widgets/login_visuals.dart';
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

class _FakeTableBackend implements PosBackend {
  _FakeTableBackend(this.tables);

  final List<Map<String, dynamic>> tables;
  final List<Map<String, dynamic>> updates = [];
  final List<Map<String, dynamic>> creates = [];

  @override
  Future<List<Map<String, dynamic>>> getTables(String companyId) async =>
      [for (final t in tables) Map<String, dynamic>.from(t)];

  @override
  Future<List<Map<String, dynamic>>> getTableSections(String companyId) async =>
      const [
        {
          'id': 'sec-main',
          'company_id': 'c1',
          'name': 'Main',
          'sort_order': 1,
          'is_active': true,
        },
        {
          'id': 'sec-ac',
          'company_id': 'c1',
          'name': 'AC',
          'sort_order': 2,
          'is_active': true,
        },
      ];

  @override
  Future<List<Map<String, dynamic>>> getUsersForCompany(
    String companyId,
  ) async => const [];

  @override
  Future<bool> isTableOccupied(String tableId) async {
    final row = tables.firstWhere((t) => t['id'] == tableId);
    return row['is_occupied'] == true;
  }

  @override
  Future<void> updateTable({
    required String id,
    required String tableNumber,
    String? section,
    String? sectionId,
    String? allocatedWaiterId,
    bool setAllocatedWaiter = false,
    int? sortOrder,
    required int seatingCapacity,
    required bool isActive,
  }) async {
    updates.add({
      'id': id,
      'table_number': tableNumber,
      'section': section,
      'sort_order': sortOrder,
    });
    final row = tables.firstWhere((t) => t['id'] == id);
    row['table_number'] = tableNumber;
    if (section != null) row['section'] = section;
    if (sortOrder != null) row['sort_order'] = sortOrder;
    row['seating_capacity'] = seatingCapacity;
    row['is_active'] = isActive;
  }

  @override
  Future<void> createTable({
    required String companyId,
    required String tableNumber,
    String? section,
    String? sectionId,
    String? allocatedWaiterId,
    int sortOrder = 0,
    required int seatingCapacity,
    bool isActive = true,
  }) async {
    final row = {
      'id': 'new-${tables.length + 1}',
      'company_id': companyId,
      'table_number': tableNumber,
      'section': section ?? 'Main',
      'section_id': sectionId,
      'allocated_waiter_id': allocatedWaiterId,
      'sort_order': sortOrder,
      'seating_capacity': seatingCapacity,
      'is_active': isActive,
      'is_occupied': false,
    };
    creates.add(row);
    tables.add(row);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => Future.value(null);
}

CafeTable _tbl(
  String id,
  String num, {
  String section = 'Main',
  int order = 0,
  bool occupied = false,
}) => CafeTable(
  id: id,
  companyId: 'c1',
  tableNumber: num,
  section: section,
  sortOrder: order,
  isOccupied: occupied,
);

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  group('FirstLetterCapsFormatter', () {
    const fmt = FirstLetterCapsFormatter();

    test('capitalizes first non-whitespace letter and preserves rest', () {
      expect(
        fmt.formatEditUpdate(
          TextEditingValue.empty,
          const TextEditingValue(
            text: 'masala dosa',
            selection: TextSelection.collapsed(offset: 11),
          ),
        ).text,
        'Masala dosa',
      );
      expect(
        fmt.formatEditUpdate(
          TextEditingValue.empty,
          const TextEditingValue(text: '  t4'),
        ).text,
        '  T4',
      );
      expect(
        fmt.formatEditUpdate(
          TextEditingValue.empty,
          const TextEditingValue(text: '100ml'),
        ).text,
        '100ml',
      );
      expect(
        fmt.formatEditUpdate(
          TextEditingValue.empty,
          const TextEditingValue(text: 'AlreadyCaps'),
        ).text,
        'AlreadyCaps',
      );
    });

    test('skips numeric, phone, email, url, password keyboard types', () {
      expect(shouldCapitalizeFirstForKeyboard(null), isTrue);
      expect(shouldCapitalizeFirstForKeyboard(TextInputType.text), isTrue);
      expect(
        shouldCapitalizeFirstForKeyboard(TextInputType.text, obscureText: true),
        isFalse,
      );
      expect(shouldCapitalizeFirstForKeyboard(TextInputType.number), isFalse);
      expect(
        shouldCapitalizeFirstForKeyboard(
          const TextInputType.numberWithOptions(decimal: true),
        ),
        isFalse,
      );
      expect(shouldCapitalizeFirstForKeyboard(TextInputType.phone), isFalse);
      expect(
        shouldCapitalizeFirstForKeyboard(TextInputType.emailAddress),
        isFalse,
      );
      expect(shouldCapitalizeFirstForKeyboard(TextInputType.url), isFalse);
    });
  });

  group('AdminTextField & FocusableTextField capitalization', () {
    testWidgets('capitalizes text fields while leaving email/number/password raw', (
      tester,
    ) async {
      final nameCtrl = TextEditingController();
      final numCtrl = TextEditingController();
      final userCtrl = TextEditingController();
      final passCtrl = TextEditingController();
      final loginNameCtrl = TextEditingController();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                AdminTextField(label: 'Item name', controller: nameCtrl),
                AdminTextField(
                  label: 'Order',
                  controller: numCtrl,
                  keyboardType: TextInputType.number,
                ),
                AdminTextField(
                  label: 'Username',
                  controller: userCtrl,
                  capitalizeFirst: false,
                ),
                FocusableTextField(
                  controller: loginNameCtrl,
                  label: 'Company Name',
                  prefixIcon: Icons.business,
                ),
                FocusableTextField(
                  controller: passCtrl,
                  label: 'Password',
                  prefixIcon: Icons.lock,
                  obscureText: true,
                ),
              ],
            ),
          ),
        ),
      );

      await tester.enterText(find.byType(TextFormField).at(0), 'plain dosa');
      await tester.enterText(find.byType(TextFormField).at(1), '12');
      await tester.enterText(find.byType(TextFormField).at(2), 'arun_k');
      await tester.enterText(find.byType(TextField).at(3), 'rasa cafe');
      await tester.enterText(find.byType(TextField).at(4), 'secret123');

      expect(nameCtrl.text, 'Plain dosa');
      expect(numCtrl.text, '12');
      expect(userCtrl.text, 'arun_k');
      expect(loginNameCtrl.text, 'Rasa cafe');
      expect(passCtrl.text, 'secret123');
    });
  });

  group('Table order shifting & sorting logic', () {
    test('adding new table at order 1 cascades existing 1->2, 2->3, 3->4', () {
      final all = [
        _tbl('1', 'T1', order: 1),
        _tbl('2', 'T2', order: 2),
        _tbl('3', 'T3', order: 3),
        _tbl('a1', 'A1', section: 'AC', order: 1),
      ];
      final shifts = computeTableOrderUpdates(
        allTables: all,
        section: 'Main',
        targetOrder: 1,
      );
      expect(
        shifts.map((s) => (s.table.tableNumber, s.newOrder)).toList(),
        [('T1', 2), ('T2', 3), ('T3', 4)],
      );
    });

    test('cascades only contiguous collisions and stops before gaps', () {
      final all = [
        _tbl('1', 'T1', order: 1),
        _tbl('2', 'T2', order: 5),
      ];
      final shifts = computeTableOrderUpdates(
        allTables: all,
        section: 'Main',
        targetOrder: 1,
      );
      expect(
        shifts.map((s) => (s.table.tableNumber, s.newOrder)).toList(),
        [('T1', 2)],
      );
    });

    test('editing existing table upward (T3: 3 -> 1) shifts T1->2, T2->3', () {
      final t3 = _tbl('3', 'T3', order: 3);
      final all = [
        _tbl('1', 'T1', order: 1),
        _tbl('2', 'T2', order: 2),
        t3,
      ];
      final shifts = computeTableOrderUpdates(
        allTables: all,
        section: 'Main',
        targetOrder: 1,
        existing: t3,
      );
      expect(
        shifts.map((s) => (s.table.tableNumber, s.newOrder)).toList(),
        [('T1', 2), ('T2', 3)],
      );
    });

    test('editing existing table downward (T1: 1 -> 3) pulls T2->1, T3->2', () {
      final t1 = _tbl('1', 'T1', order: 1);
      final all = [
        t1,
        _tbl('2', 'T2', order: 2),
        _tbl('3', 'T3', order: 3),
      ];
      final shifts = computeTableOrderUpdates(
        allTables: all,
        section: 'Main',
        targetOrder: 3,
        existing: t1,
      );
      expect(
        shifts.map((s) => (s.table.tableNumber, s.newOrder)).toList(),
        [('T2', 1), ('T3', 2)],
      );
    });

    test('dragging 3rd table to 1st renumbers section 1..3', () {
      final sec = [
        _tbl('1', 'T1', order: 1),
        _tbl('2', 'T2', order: 2),
        _tbl('3', 'T3', order: 3),
      ];
      final shifts = computeSectionDragUpdates(
        sectionTables: sec,
        fromIndex: 2,
        toIndex: 0,
      );
      expect(
        shifts.map((s) => (s.table.tableNumber, s.newOrder)).toList(),
        [('T3', 1), ('T1', 2), ('T2', 3)],
      );
    });

    test('compareCafeTablesByOrder sorts explicit orders before 0/auto', () {
      final list = [
        _tbl('2', 'T2', order: 0),
        _tbl('3', 'T3', order: 2),
        _tbl('1', 'T1', order: 1),
        _tbl('10', 'T10', order: 0),
      ]..sort(compareCafeTablesByOrder);
      expect(list.map((t) => t.tableNumber), ['T1', 'T3', 'T2', 'T10']);
    });
  });

  group('TableMasterScreen integration', () {
    final admin = UserProfile(
      id: 'u1',
      companyId: 'c1',
      employeeCode: 'E01',
      fullName: 'Admin',
      role: 'admin',
      isActive: true,
      createdAt: DateTime(2026),
    );

    Widget buildScreen() => ProviderScope(
      overrides: [
        authStateProvider.overrideWith(() => _FakeAuthNotifier(admin)),
        currentAccessProvider.overrideWithValue(Access.admin),
      ],
      child: MaterialApp(
        home: TableMasterScreen(hasNetworkCheck: () async => true),
      ),
    );

    testWidgets(
      'checks duplicate table name, previews & shifts order 1->2->3, and supports drag to first',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final fake = _FakeTableBackend([
          {
            'id': 't1',
            'company_id': 'c1',
            'table_number': 'T1',
            'section': 'Main',
            'sort_order': 1,
            'seating_capacity': 4,
            'is_active': true,
            'is_occupied': false,
          },
          {
            'id': 't2',
            'company_id': 'c1',
            'table_number': 'T2',
            'section': 'Main',
            'sort_order': 2,
            'seating_capacity': 4,
            'is_active': true,
            'is_occupied': false,
          },
        ]);
        Backend.use(fake);

        await tester.pumpWidget(buildScreen());
        await tester.pumpAndSettle();

        expect(find.text('T1'), findsOneWidget);
        expect(find.text('T2'), findsOneWidget);

        // Drag T2 onto T1 -> T2 becomes #1, T1 becomes #2
        final t2Center = tester.getCenter(find.text('T2'));
        final t1Center = tester.getCenter(find.text('T1'));
        final gesture = await tester.startGesture(t2Center);
        await tester.pump(const Duration(milliseconds: 50));
        await gesture.moveTo(t1Center);
        await tester.pump(const Duration(milliseconds: 50));
        await gesture.up();
        await tester.pumpAndSettle();

        expect(fake.tables.firstWhere((t) => t['id'] == 't2')['sort_order'], 1);
        expect(fake.tables.firstWhere((t) => t['id'] == 't1')['sort_order'], 2);

        // Open Add table editor in side panel
        await tester.tap(find.text('Add table').first);
        await tester.pumpAndSettle();

        // Typing lowercase 't1' auto-capitalizes first letter to 'T1' and triggers duplicate check
        final nameField = find.byType(TextFormField).at(0);
        final orderField = find.byType(TextFormField).at(1);
        await tester.enterText(nameField, 't1');
        await tester.enterText(orderField, '1');
        await tester.pump();

        expect(
          find.text('Order 1 is in use — will shift: T2 (1 → 2), T1 (2 → 3)'),
          findsOneWidget,
        );

        await tester.tap(find.text('Add table').last);
        await tester.pumpAndSettle();
        expect(find.text('Table "T1" already exists'), findsOneWidget);

        // Change to unique lowercase 't3' -> becomes 'T3', saves with order 1 and shifts T2->2, T1->3
        await tester.enterText(nameField, 't3');
        await tester.pump();
        await tester.tap(find.text('Add table').last);
        await tester.pumpAndSettle();

        expect(fake.creates.length, 1);
        expect(fake.creates.first['table_number'], 'T3');
        expect(fake.creates.first['sort_order'], 1);
        expect(fake.tables.firstWhere((t) => t['id'] == 't2')['sort_order'], 2);
        expect(fake.tables.firstWhere((t) => t['id'] == 't1')['sort_order'], 3);
      },
    );
  });
}
