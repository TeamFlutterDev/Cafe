import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'core/theme/app_theme.dart';
import 'core/local/app_bootstrap.dart';
import 'core/routing/app_router.dart';
import 'core/services/push_service.dart';
import 'core/widgets/idle_timeout_guard.dart';
import 'core/widgets/web_layout.dart';
import 'features/setup/setup_flow.dart';
import 'providers/providers.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Edge-to-edge: app draws behind transparent status & nav bars (like Swiggy/Blinkit)
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);

  final ready = await AppBootstrap.start();
  runApp(ProviderScope(child: AppRoot(initiallyReady: ready)));
}

/// Shows the first-launch setup until this device knows its server, then the
/// normal app.
class AppRoot extends StatefulWidget {
  const AppRoot({super.key, required this.initiallyReady});

  final bool initiallyReady;

  @override
  State<AppRoot> createState() => _AppRootState();
}

class _AppRootState extends State<AppRoot> {
  late bool _ready = widget.initiallyReady;

  /// Setup was re-opened from "Change server", so it can be cancelled.
  bool _changingServer = false;

  @override
  void initState() {
    super.initState();
    AppBootstrap.setupRequested.addListener(_onSetupRequested);
    if (_ready) _afterReady();
  }

  @override
  void dispose() {
    AppBootstrap.setupRequested.removeListener(_onSetupRequested);
    super.dispose();
  }

  void _onSetupRequested() {
    if (!mounted) return;
    setState(() {
      _ready = false;
      _changingServer = true;
    });
  }

  void _cancelServerChange() => setState(() {
    _ready = true;
    _changingServer = false;
  });

  // Best-effort: enables registration-OTP push on owner/super-admin devices.
  // Skipped in Local mode so Wi-Fi/LAN terminals never invoke Firebase/Cloud
  // services; no-ops gracefully in Cloud mode when Firebase isn't configured.
  Future<void> _afterReady() =>
      AppBootstrap.isLocalMode ? Future.value() : PushService.init();

  Future<void> _setupDone() async {
    final ready = await AppBootstrap.start();
    if (!mounted) return;
    setState(() {
      _ready = ready;
      _changingServer = false;
    });
    if (ready) unawaited(_afterReady());
  }

  @override
  Widget build(BuildContext context) {
    if (_ready) return const CafePosApp();
    return MaterialApp(
      title: 'RasaBhojan',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode: ThemeMode.dark,
      home: SetupFlow(
        onDone: _setupDone,
        onCancel: _changingServer ? _cancelServerChange : null,
      ),
    );
  }
}

class CafePosApp extends ConsumerWidget {
  const CafePosApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isDark = ref.watch(isDarkModeProvider);
    // `Provider`-cached (core/routing/app_router.dart) — this watch does NOT
    // rebuild the GoRouter on every theme toggle; it only re-reads the same
    // cached instance, which is required (recreating it would reset in-app
    // navigation history and break browser back/forward on web).
    final router = ref.watch(appRouterProvider);

    // Transparent bars; icon brightness flips with the app theme
    final overlayStyle = SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarDividerColor: Colors.transparent,
      statusBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
      systemNavigationBarIconBrightness: isDark
          ? Brightness.light
          : Brightness.dark,
    );

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: overlayStyle,
      child: MaterialApp.router(
        title: 'RasaBhojan',
        debugShowCheckedModeBanner: false,
        theme: WebLayout.enabled
            ? AppTheme.adaptForWeb(AppTheme.lightTheme)
            : AppTheme.lightTheme,
        darkTheme: WebLayout.enabled
            ? AppTheme.adaptForWeb(AppTheme.darkTheme)
            : AppTheme.darkTheme,
        scrollBehavior: WebLayout.enabled ? const WebScrollBehavior() : null,
        themeMode: isDark ? ThemeMode.dark : ThemeMode.light,
        routerConfig: router,
        builder: (context, child) =>
            IdleTimeoutGuard(child: child ?? const SizedBox.shrink()),
      ),
    );
  }
}
