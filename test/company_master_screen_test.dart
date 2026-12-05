import 'package:cafe/features/admin/presentation/company_master_screen.dart';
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

final _testUser = UserProfile(
  id: 'u1',
  companyId: 'c1',
  employeeCode: 'ADM01',
  fullName: 'Aarav Mehta',
  username: 'aarav',
  role: 'admin',
);

Map<String, dynamic> _sampleCompanyJson() => {
  'id': 'c1',
  'company_code': 'AROMA',
  'company_name': 'Aroma Cafe',
  'email': 'hello@aromacafe.in',
  'phone': '9876543210',
  'address': '42 MG Road, Indiranagar',
  'city': 'Bengaluru Urban',
  'state': 'Karnataka',
  'country': 'India',
  'has_gst': true,
  'gstin': '29ABCDE1234F1Z5',
  'pan_number': 'ABCDE1234F',
  'has_table_management': true,
  'has_item_variants': false,
  'show_item_images': true,
  'is_active': true,
};

void _setViewport(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

Future<void> _pumpCompanyMaster(
  WidgetTester tester, {
  Future<Map<String, dynamic>?> Function(String)? loadCompany,
  Future<void> Function(String, Map<String, dynamic>)? saveCompany,
  ThemeData? theme,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        authStateProvider.overrideWith(() => _FakeAuthNotifier(_testUser)),
      ],
      child: MaterialApp(
        theme: theme,
        home: CompanyMasterScreen(
          loadCompany: loadCompany ?? (_) async => _sampleCompanyJson(),
          saveCompany: saveCompany ?? (_, __) async {},
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  testWidgets('Desktop (1280x760) fits form and live preview with zero scroll', (
    tester,
  ) async {
    _setViewport(tester, const Size(1280, 760));
    await _pumpCompanyMaster(tester);

    expect(find.text('Company Master'), findsOneWidget);
    expect(find.text('LIVE BILL PREVIEW'), findsOneWidget);
    expect(find.text('AROMA CAFE'), findsOneWidget);
    expect(find.text('Bill Preview'), findsNothing);

    final scrollables = tester.widgetList<Scrollable>(find.byType(Scrollable));
    for (final s in scrollables) {
      final state = tester.state<ScrollableState>(find.byWidget(s));
      expect(state.position.maxScrollExtent, equals(0.0));
    }
  });

  testWidgets(
    'Shell desktop content width (980x720) keeps side-by-side preview and zero scroll',
    (tester) async {
      // Simulates 1280x720 window with 300px expanded side nav in home_shell.
      _setViewport(tester, const Size(980, 720));
      await _pumpCompanyMaster(tester);

      expect(find.text('LIVE BILL PREVIEW'), findsOneWidget);
      final verticalScrolls = tester
          .widgetList<Scrollable>(find.byType(Scrollable))
          .where((s) => s.axisDirection == AxisDirection.down);
      expect(verticalScrolls, isNotEmpty);
      for (final s in verticalScrolls) {
        final state = tester.state<ScrollableState>(find.byWidget(s));
        expect(state.position.maxScrollExtent, equals(0.0));
      }
    },
  );

  testWidgets('Tablet (768x1024) fits without scroll and opens preview dialog', (
    tester,
  ) async {
    _setViewport(tester, const Size(768, 1024));
    await _pumpCompanyMaster(tester);

    final listScroll = tester.state<ScrollableState>(
      find
          .byWidgetPredicate(
            (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
          )
          .first,
    );
    expect(listScroll.position.maxScrollExtent, equals(0.0));

    await tester.tap(find.text('Bill Preview'));
    await tester.pumpAndSettle();
    expect(find.text('LIVE BILL PREVIEW'), findsOneWidget);
    expect(find.text('AROMA CAFE'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.close_rounded));
    await tester.pumpAndSettle();
    expect(find.text('LIVE BILL PREVIEW'), findsNothing);
  });

  testWidgets('Mobile (390x844) stays compact and opens preview bottom sheet', (
    tester,
  ) async {
    _setViewport(tester, const Size(390, 844));
    await _pumpCompanyMaster(tester);

    final listScroll = tester.state<ScrollableState>(
      find
          .byWidgetPredicate(
            (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
          )
          .first,
    );
    // Keep mobile scroll short (previous layout exceeded ~1500px scroll).
    expect(listScroll.position.maxScrollExtent, lessThan(260));

    await tester.tap(find.text('Preview'));
    await tester.pumpAndSettle();
    expect(find.text('LIVE BILL PREVIEW'), findsOneWidget);
    expect(find.text('AROMA CAFE'), findsOneWidget);
  });

  testWidgets('Editing updates live preview and saves changes cleanly', (
    tester,
  ) async {
    _setViewport(tester, const Size(1280, 800));
    String? savedCompanyId;
    Map<String, dynamic>? savedPayload;

    await _pumpCompanyMaster(
      tester,
      saveCompany: (id, data) async {
        savedCompanyId = id;
        savedPayload = data;
      },
    );

    expect(find.text('All changes saved'), findsOneWidget);

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Aroma Cafe'),
      'Bistro Prime',
    );
    await tester.pump();

    expect(find.text('You have unsaved changes'), findsOneWidget);
    expect(find.text('BISTRO PRIME'), findsOneWidget);

    // Toggle GST off -> CGST/SGST lines disappear from live preview.
    await tester.tap(find.text('Enable GST'));
    await tester.pump();
    expect(find.text('CGST 2.5%'), findsNothing);

    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();

    expect(savedCompanyId, 'c1');
    expect(savedPayload?['company_name'], 'Bistro Prime');
    expect(savedPayload?['has_gst'], isFalse);
    expect(find.text('All changes saved'), findsOneWidget);

    // Advance past toast auto-dismiss timer so no pending timers remain.
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
  });

  testWidgets(
    'Narrow wide-preview (860x760), dark theme, validation, and discard work cleanly',
    (tester) async {
      _setViewport(tester, const Size(860, 760));
      var saveCalled = false;

      await _pumpCompanyMaster(
        tester,
        theme: ThemeData.dark(useMaterial3: true),
        saveCompany: (_, __) async {
          saveCalled = true;
        },
      );

      expect(find.text('LIVE BILL PREVIEW'), findsOneWidget);

      // Invalid GSTIN should fail validation and block save.
      await tester.enterText(
        find.widgetWithText(TextFormField, '29ABCDE1234F1Z5'),
        'BADGST',
      );
      await tester.pump();
      expect(find.text('You have unsaved changes'), findsOneWidget);

      await tester.tap(find.text('Save changes'));
      await tester.pumpAndSettle();
      expect(find.text('Invalid GSTIN (15 chars)'), findsOneWidget);
      expect(saveCalled, isFalse);

      // Discard reloads original company data and clears dirty state.
      await tester.tap(find.text('Discard'));
      await tester.pumpAndSettle();
      expect(find.text('All changes saved'), findsOneWidget);
      expect(find.text('GSTIN: 29ABCDE1234F1Z5'), findsOneWidget);
    },
  );
}
