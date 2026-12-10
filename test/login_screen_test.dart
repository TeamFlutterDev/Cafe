import 'package:cafe/core/theme/app_theme.dart';
import 'package:cafe/features/auth/presentation/login_screen.dart';
import 'package:cafe/features/auth/presentation/widgets/login_visuals.dart';
import 'package:cafe/models/models.dart';
import 'package:cafe/providers/providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

class _FakeAuthNotifier extends AuthNotifier {
  String? lastInput;
  String? lastPassword;
  bool? lastForce;

  @override
  AsyncValue<UserProfile?> build() => const AsyncValue.data(null);

  @override
  Future<void> signIn(
    String input,
    String password, {
    bool force = false,
  }) async {
    lastInput = input;
    lastPassword = password;
    lastForce = force;
  }
}

void _setViewport(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

Future<ProviderContainer> _pumpLoginScreen(
  WidgetTester tester, {
  _FakeAuthNotifier? authNotifier,
  bool? isLocalMode,
  bool? isLocalConfigured,
  String? localServerLabel,
  Future<void> Function()? onSwitchServer,
}) async {
  final notifier = authNotifier ?? _FakeAuthNotifier();
  late ProviderContainer container;

  await tester.pumpWidget(
    ProviderScope(
      overrides: [authStateProvider.overrideWith(() => notifier)],
      child: Consumer(
        builder: (context, ref, _) {
          container = ProviderScope.containerOf(context);
          final isDark = ref.watch(isDarkModeProvider);
          return MaterialApp(
            theme: AppTheme.lightTheme,
            darkTheme: AppTheme.darkTheme,
            themeMode: isDark ? ThemeMode.dark : ThemeMode.light,
            home: LoginScreen(
              isLocalMode: isLocalMode,
              isLocalConfigured: isLocalConfigured,
              localServerLabel: localServerLabel,
              onSwitchServer: onSwitchServer,
            ),
          );
        },
      ),
    ),
  );

  // Allow staggered entrance animations to settle without waiting forever on
  // continuous ambient backdrop loops.
  await tester.pump(const Duration(milliseconds: 700));
  return container;
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  testWidgets(
    'Desktop (1280x800) shows Local Storage setup bar and locks sign-in until configured',
    (tester) async {
      _setViewport(tester, const Size(1280, 800));
      await _pumpLoginScreen(tester, isLocalConfigured: false);

      expect(find.byType(BrandIntroductionPanel), findsOneWidget);
      expect(find.byType(MobileHeroBanner), findsNothing);
      expect(find.text('Local Storage Configuration Required'), findsOneWidget);
      expect(find.text('Configure Local Storage'), findsOneWidget);
      expect(find.text('Sign In (Setup Required)'), findsOneWidget);
      // Cloud registration is temporarily commented out for Local-first setup.
      expect(find.text('Register your company'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Short desktop viewport (1000x520) avoids orbital overflow', (
    tester,
  ) async {
    _setViewport(tester, const Size(1000, 520));
    await _pumpLoginScreen(tester);

    expect(find.byType(BrandIntroductionPanel), findsOneWidget);
    expect(find.text('Floor & Tables'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Mobile (390x844) renders curved aroma hero and sign-in sheet', (
    tester,
  ) async {
    _setViewport(tester, const Size(390, 844));
    await _pumpLoginScreen(tester);

    expect(find.byType(MobileHeroBanner), findsOneWidget);
    expect(find.byType(BrandIntroductionPanel), findsNothing);
    expect(find.text('Sign in to RasaBhojan'), findsOneWidget);
    expect(find.text('POS • Kitchen Sync • Floor Tables'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Theme toggle pill switches between Light and Dark mode', (
    tester,
  ) async {
    _setViewport(tester, const Size(1280, 800));
    final container = await _pumpLoginScreen(tester);

    expect(container.read(isDarkModeProvider), isFalse);
    await tester.tap(find.byType(ThemeModePill));
    await tester.pump(const Duration(milliseconds: 300));
    expect(container.read(isDarkModeProvider), isTrue);

    await tester.tap(find.byType(ThemeModePill));
    await tester.pump(const Duration(milliseconds: 300));
    expect(container.read(isDarkModeProvider), isFalse);
  });

  testWidgets('Form validates empty input, toggles password, and signs in when configured', (
    tester,
  ) async {
    _setViewport(tester, const Size(1280, 800));
    final fakeAuth = _FakeAuthNotifier();
    await _pumpLoginScreen(
      tester,
      authNotifier: fakeAuth,
      isLocalConfigured: true,
    );

    // Empty submit triggers validation toast & does not call signIn.
    await tester.tap(find.text('Sign In'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(
      find.text('Please enter username/email and password'),
      findsOneWidget,
    );
    expect(fakeAuth.lastInput, isNull);

    // Let top toast finish its 3s lifecycle before test teardown.
    await tester.pump(const Duration(seconds: 4));

    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'admin@rasabhojan.in');
    await tester.enterText(fields.at(1), 'secret123');
    await tester.pump();

    // Password starts obscured; tapping visibility icon reveals it.
    expect(tester.widget<TextField>(fields.at(1)).obscureText, isTrue);
    await tester.tap(find.byIcon(Icons.visibility_off_outlined));
    await tester.pump(const Duration(milliseconds: 200));
    expect(tester.widget<TextField>(fields.at(1)).obscureText, isFalse);

    await tester.tap(find.text('Sign In'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(fakeAuth.lastInput, 'admin@rasabhojan.in');
    expect(fakeAuth.lastPassword, 'secret123');
    expect(fakeAuth.lastForce, isFalse);
  });

  testWidgets('Static login preview assets are bundled in pubspec', (
    tester,
  ) async {
    final darkBytes = await rootBundle.load(
      'assets/login_preview_dark_desktop.jpg',
    );
    final lightBytes = await rootBundle.load(
      'assets/login_preview_light_mobile.jpg',
    );

    expect(darkBytes.lengthInBytes, greaterThan(0));
    expect(lightBytes.lengthInBytes, greaterThan(0));
  });

  testWidgets('Local mode hides company registration and shows server switch', (
    tester,
  ) async {
    _setViewport(tester, const Size(1280, 800));
    var switched = false;
    await _pumpLoginScreen(
      tester,
      isLocalMode: true,
      localServerLabel: '127.0.0.1:3306 / cafe',
      onSwitchServer: () async => switched = true,
    );

    expect(find.text('Register your company'), findsNothing);
    expect(find.text('127.0.0.1:3306 / cafe'), findsNWidgets(2));
    await tester.tap(find.text('Change server'));
    await tester.pump();
    expect(switched, isTrue);
  });
}
