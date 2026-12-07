import 'package:cafe/core/services/device_settings_service.dart';
import 'package:cafe/features/admin/presentation/settings_screen.dart';
import 'package:cafe/models/company_settings.dart';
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
  'company_code': 'CAFE',
  'company_name': 'RasaBhojan Cafe',
  'has_gst': true,
  'gstin': '33ABCDE1234F1Z5',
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

Future<void> _pumpSettings(
  WidgetTester tester, {
  Future<Map<String, dynamic>?> Function(String)? loadCompany,
  Future<void> Function(String, Map<String, dynamic>)? saveCompany,
  Future<Map<String, dynamic>?> Function(String)? loadSettings,
  Future<void> Function(Map<String, dynamic>)? saveSettings,
  Future<List<Map<String, dynamic>>> Function(String)? loadNumberSeries,
  Future<DeviceSettings> Function()? loadDeviceSettings,
  Future<void> Function(DeviceSettings)? saveDeviceSettings,
  ThemeData? theme,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        authStateProvider.overrideWith(() => _FakeAuthNotifier(_testUser)),
      ],
      child: MaterialApp(
        theme: theme,
        home: SettingsScreen(
          loadCompany: loadCompany ?? (_) async => _sampleCompanyJson(),
          saveCompany: saveCompany ?? (_, __) async {},
          loadSettings:
              loadSettings ??
              (_) async => CompanySettings.defaultsFor(
                'c1',
                companyCode: 'CAFE',
              ).toJson(),
          saveSettings: saveSettings ?? (_) async {},
          loadNumberSeries: loadNumberSeries ?? (_) async => const [],
          loadDeviceSettings:
              loadDeviceSettings ?? () async => const DeviceSettings(deviceCode: 'P1'),
          saveDeviceSettings: saveDeviceSettings ?? (_) async {},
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

  testWidgets('Numbering tab updates live samples and saves bill & KOT config', (
    tester,
  ) async {
    _setViewport(tester, const Size(1280, 900));
    Map<String, dynamic>? savedSettings;
    DeviceSettings? savedDevice;

    final fy = financialYearFor(businessDateFor(DateTime.now()));
    await _pumpSettings(
      tester,
      saveSettings: (data) async => savedSettings = data,
      saveDeviceSettings: (dev) async => savedDevice = dev,
    );

    expect(find.text('Settings'), findsOneWidget);
    expect(find.text('CAFE/$fy/000001'), findsWidgets);
    expect(find.text('K0042'), findsOneWidget);

    // Switch Bill numbering to Device-wise
    await tester.tap(find.text('Device-wise').first);
    await tester.pump();
    expect(find.text('CAFE/P1/$fy/000001'), findsWidgets);
    expect(find.text('You have unsaved changes'), findsOneWidget);

    // Enable separate Takeaway series
    await tester.tap(find.text('Separate series for Takeaway / Delivery'));
    await tester.pumpAndSettle();
    expect(find.text('TA/P1/$fy/000001'), findsOneWidget);

    // Scroll down to KOT card and switch KOT numbering to Device-wise
    await tester.drag(find.byType(ListView), const Offset(0, -400));
    await tester.pumpAndSettle();
    final kotDeviceWise = find.text('Device-wise').last;
    await tester.tap(kotDeviceWise);
    await tester.pump();
    expect(find.text('P1-K0042'), findsOneWidget);

    // Save changes
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();

    expect(savedSettings?['bill_number_mode'], 'device');
    expect(savedSettings?['takeaway_separate_series'], isTrue);
    expect(savedSettings?['kot_number_mode'], 'device');
    expect(savedDevice?.deviceCode, 'P1');
    expect(find.text('All changes saved'), findsOneWidget);

    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
  });

  testWidgets('Shows non-blocking defaults banner when Step 3 SQL is missing', (
    tester,
  ) async {
    _setViewport(tester, const Size(1280, 900));
    DeviceSettings? savedDevice;

    await _pumpSettings(
      tester,
      loadSettings: (_) async => throw Exception(
        'PostgrestException(message: Could not find the table '
        "'public.company_settings' in the schema cache, code: PGRST205)",
      ),
      saveSettings: (_) async => throw Exception('PGRST205'),
      saveDeviceSettings: (dev) async => savedDevice = dev,
    );

    expect(
      find.textContaining('Step 3 SQL has not been run in Supabase yet'),
      findsOneWidget,
    );
    // Live sample preview still works from company defaults.
    final fy = financialYearFor(businessDateFor(DateTime.now()));
    expect(find.text('CAFE/$fy/000001'), findsWidgets);

    // Saving still persists device-local settings without crashing.
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();
    expect(savedDevice?.deviceCode, 'P1');

    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
  });

  testWidgets('Tax & other settings tab edits, validates GSTIN, and discards cleanly', (
    tester,
  ) async {
    _setViewport(tester, const Size(1280, 900));
    Map<String, dynamic>? savedSettings;
    Map<String, dynamic>? savedCompany;
    DeviceSettings? savedDevice;

    await _pumpSettings(
      tester,
      theme: ThemeData.dark(useMaterial3: true),
      saveSettings: (data) async => savedSettings = data,
      saveCompany: (_, data) async => savedCompany = data,
      saveDeviceSettings: (dev) async => savedDevice = dev,
    );

    await tester.tap(find.text('Tax & other settings'));
    await tester.pumpAndSettle();

    expect(find.text('Tax & charges'), findsOneWidget);
    expect(find.text('Ordering & billing'), findsOneWidget);
    expect(find.text('Kitchen'), findsOneWidget);
    expect(find.text('Security'), findsOneWidget);
    expect(find.text('Server'), findsOneWidget);
    expect(find.text('Change server'), findsOneWidget);

    // Switch GST type to Composition
    await tester.tap(find.text('Composition'));
    await tester.pump();
    expect(
      find.textContaining('Small restaurants under the composition scheme'),
      findsOneWidget,
    );

    // Invalid GSTIN should block save
    await tester.enterText(
      find.widgetWithText(TextFormField, '33ABCDE1234F1Z5'),
      'BAD',
    );
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();
    expect(find.text('Invalid GSTIN'), findsOneWidget);
    expect(savedSettings, isNull);

    // Discard restores original state
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    expect(find.text('All changes saved'), findsOneWidget);
    expect(find.widgetWithText(TextFormField, '33ABCDE1234F1Z5'), findsOneWidget);

    // Toggle per-device chime & GST type to No GST and save
    await tester.tap(find.text('No GST'));
    await tester.tap(find.text('New KOT chime'));
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();

    expect(savedSettings?['gst_type'], 'none');
    expect(savedCompany?['has_gst'], isFalse);
    expect(savedDevice?.kitchenChimeEnabled, isFalse);

    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
  });

  testWidgets('Mobile viewport (390x844) renders both tabs without overflow', (
    tester,
  ) async {
    _setViewport(tester, const Size(390, 844));
    await _pumpSettings(tester);
    expect(find.text('Bill number'), findsOneWidget);

    await tester.tap(find.text('Tax & other settings'));
    await tester.pumpAndSettle();
    expect(find.text('Tax & charges'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
