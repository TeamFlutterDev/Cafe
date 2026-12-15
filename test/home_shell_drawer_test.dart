import 'dart:convert';

import 'package:cafe/core/backend/backend.dart';
import 'package:cafe/core/backend/pos_backend.dart';
import 'package:cafe/features/pos/presentation/modern_pos_screen.dart';
import 'package:cafe/features/reports/sales_reports_screen.dart';
import 'package:cafe/home_shell.dart';
import 'package:cafe/models/access.dart';
import 'package:cafe/models/company_settings.dart';
import 'package:cafe/models/menu_timing.dart';
import 'package:cafe/models/models.dart';
import 'package:cafe/providers/providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeBackend implements PosBackend {
  @override
  dynamic noSuchMethod(Invocation call) {
    if (call.memberName == #getCategories) return Future.value(<Map<String, dynamic>>[]);
    if (call.memberName == #getSections) return Future.value(<Map<String, dynamic>>[]);
    if (call.memberName == #getBills) return Future.value(<Map<String, dynamic>>[]);
    if (call.memberName == #getCashRegisterSessions) return Future.value(<Map<String, dynamic>>[]);
    if (call.memberName == #getItemGroups) return Future.value(<Map<String, dynamic>>[]);
    if (call.memberName == #getCompanyHsns) return Future.value(<Map<String, dynamic>>[]);
    if (call.memberName == #getItemCategories) return Future.value(<Map<String, dynamic>>[]);
    if (call.memberName == #getMenuSessions) return Future.value(<Map<String, dynamic>>[]);
    if (call.memberName == #getItemMenuSessions) return Future.value(<Map<String, dynamic>>[]);
    if (call.memberName == #getVariantsByGroup) return Future.value(<Map<String, dynamic>>[]);
    return Future.value(null);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  Future<ProviderContainer> mountShell(
    WidgetTester tester, {
    Access access = Access.admin,
    bool startCollapsed = false,
  }) async {
    SharedPreferences.setMockInitialValues({
      'user_session': jsonEncode({
        'id': 'u1',
        'company_id': 'c1',
        'user_role': 'admin',
        'user_name': 'Arjun Kumar',
        'employee_code': 'A1',
      }),
      'nav_collapsed': startCollapsed,
    });
    Backend.use(_FakeBackend());
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final user = UserProfile.fromJson({
      'id': 'u1',
      'company_id': 'c1',
      'user_role': 'admin',
      'user_name': 'Arjun Kumar',
      'employee_code': 'A1',
    });

    final container = ProviderContainer(
      overrides: [
        itemGroupsProvider.overrideWith((ref, id) async => const []),
        allItemsProvider.overrideWith((ref, id) async => const []),
        companyProvider.overrideWith(
          (ref, id) async => Company(
            id: 'c1',
            companyName: 'Rasabhojan',
            companyCode: 'RB01',
            createdAt: DateTime(2026, 1, 1),
          ),
        ),
        companySettingsProvider.overrideWith(
          (ref, id) async => const CompanySettings(companyId: 'c1'),
        ),
        tablesProvider.overrideWith((ref, id) async => const []),
        currentAccessProvider.overrideWithValue(access),
        menuTimingProvider.overrideWith(
          (ref, id) async => MenuTimingData(
            sessions: const [],
            itemSessions: const {},
          ),
        ),
        menuClockProvider.overrideWith(
          (ref) => Stream.value(DateTime(2026, 12, 9, 10, 0)),
        ),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(home: AuthenticatedShell(user: user)),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    return container;
  }

  testWidgets('Expanded drawer shows 4 modules and keeps only 1 open at a time', (
    tester,
  ) async {
    final container = await mountShell(tester);

    // All 4 module headers are present.
    expect(find.text('POS & Service'), findsOneWidget);
    expect(find.text('Sales & Accounts'), findsOneWidget);
    expect(find.text('Menu & Stock'), findsOneWidget);
    expect(find.text('Store & Admin'), findsOneWidget);
    expect(find.text('MODULES (4)'), findsOneWidget);

    // Default expanded group is POS & Service.
    expect(find.text('POS Terminal'), findsOneWidget);
    expect(find.text('Tables & KOT'), findsOneWidget);
    expect(find.text('Bills & History'), findsNothing);

    // Opening Sales & Accounts closes POS & Service.
    await tester.tap(find.text('Sales & Accounts'));
    await tester.pumpAndSettle();

    expect(find.text('Bills & History'), findsOneWidget);
    expect(find.text('Cash Register'), findsOneWidget);
    expect(find.text('Sales Reports'), findsOneWidget);
    expect(find.text('POS Terminal'), findsNothing);

    // Opening Menu & Stock closes Sales & Accounts.
    await tester.tap(find.text('Menu & Stock'));
    await tester.pumpAndSettle();

    expect(find.text('Categories & Sections'), findsOneWidget);
    expect(find.text('Menu Timings'), findsNothing);
    expect(find.text('Stock & Inventory'), findsOneWidget);
    expect(find.text('Bills & History'), findsNothing);

    // Tapping the currently open module collapses it.
    await tester.tap(find.text('Menu & Stock'));
    await tester.pumpAndSettle();

    expect(find.text('Categories & Sections'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    container.dispose();
  });

  testWidgets('Collapsed rail shows 4 icons and flyout opens sub-modules', (
    tester,
  ) async {
    final container = await mountShell(tester);

    // Collapse via the toggle button.
    await tester.tap(find.byTooltip('Collapse menu'));
    await tester.pumpAndSettle();

    expect(tester.getTopLeft(find.byType(ModernPosScreen)).dx, 88);
    expect(find.text('Service'), findsOneWidget);
    expect(find.text('Accounts'), findsOneWidget);
    expect(find.text('Catalog'), findsOneWidget);
    expect(find.text('Admin'), findsOneWidget);

    // Tap Accounts rail icon -> flyout popover shows sub-modules.
    await tester.tap(find.text('Accounts'));
    await tester.pumpAndSettle();

    expect(find.text('Sales & Accounts'), findsOneWidget);
    expect(find.text('Bills & History'), findsOneWidget);
    expect(find.text('Cash Register'), findsOneWidget);
    expect(find.text('Sales Reports'), findsOneWidget);

    // Tap Sales Reports in flyout -> navigates to SalesReportsScreen & closes flyout.
    await tester.tap(find.text('Sales Reports'));
    await tester.pumpAndSettle();

    expect(find.byType(SalesReportsScreen), findsOneWidget);
    expect(find.text('Bills & History'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    container.dispose();
  });

  for (final (access, message) in [
    (const Access({}, roleKey: 'captain', roleName: 'Captain'),
     'Your role has no access yet'),
    (Access.unavailable, 'Your role could not be loaded'),
  ]) {
    testWidgets('No screens: "$message"', (tester) async {
      final container = await mountShell(tester, access: access);
      expect(find.text('No screens to open'), findsOneWidget);
      expect(find.textContaining(message), findsOneWidget);
      expect(
        find.textContaining(access.roleLabel('kitchen').toUpperCase()),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
    });
  }

  testWidgets('Role without admin/sales access hides empty module groups', (
    tester,
  ) async {
    const kitchenOnly = Access(
      {'kit.view': AccessLevel.allow},
      isAdmin: false,
    );
    final container = await mountShell(tester, access: kitchenOnly);

    expect(find.text('MODULES (1)'), findsOneWidget);
    expect(find.text('POS & Service'), findsOneWidget);
    expect(find.text('Kitchen Monitor'), findsOneWidget);
    expect(find.text('Sales & Accounts'), findsNothing);
    expect(find.text('Menu & Stock'), findsNothing);
    expect(find.text('Store & Admin'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    container.dispose();
  });

  testWidgets('Switching drawer items fades without grey intermediate background', (
    tester,
  ) async {
    final container = await mountShell(tester);

    await tester.tap(find.text('Menu & Stock'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Item Group'));
    await tester.pumpAndSettle();

    // Switch to Item Variant and inspect the deselected Item Group tile mid-fade.
    await tester.tap(find.text('Item Variant'));
    await tester.pump(const Duration(milliseconds: 80));

    final groupTile = find.ancestor(
      of: find.text('Item Group'),
      matching: find.byType(AnimatedContainer),
    );
    final anim = tester.widget<AnimatedContainer>(groupTile.first);
    final dec = anim.decoration! as BoxDecoration;
    // Unselected color must be white-alpha (0x00FFFFFF), never transparent black
    // (0x00000000), which would interpolate through grey during deselection.
    expect(dec.color!.r, closeTo(1.0, 0.01));
    expect(dec.color!.g, closeTo(1.0, 0.01));
    expect(dec.color!.b, closeTo(1.0, 0.01));

    final ink = tester.widget<InkWell>(
      find.ancestor(
        of: find.text('Item Group'),
        matching: find.byType(InkWell),
      ).first,
    );
    expect(ink.highlightColor, isNotNull);
    expect(ink.focusColor, isNotNull);

    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox.shrink());
    container.dispose();
  });
}
