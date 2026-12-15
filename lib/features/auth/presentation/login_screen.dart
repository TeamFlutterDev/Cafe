import 'dart:async';
import 'dart:ui';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/local/app_bootstrap.dart';
import '../../../core/local/app_mode.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/api_helper.dart';
import '../../../providers/providers.dart';
import '../../setup/local_storage_setup_dialog.dart';
import '../../sync/sync_widgets.dart';
// Temporarily commented out while focusing on Local Storage setup:
// import 'company_registration_screen.dart';
import 'widgets/login_visuals.dart';

// Re-exported for the sibling onboarding screens that share these primitives.
export 'widgets/login_visuals.dart'
    show
        AmbientBackground,
        BrandIntroductionPanel,
        FocusableTextField,
        ScaleButton;

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({
    super.key,
    this.isLocalMode,
    this.isLocalConfigured,
    this.localServerLabel,
    this.onSwitchServer,
    this.onConfigureLocalStorage,
  });

  /// Overrides [AppBootstrap.isLocalMode] in tests.
  final bool? isLocalMode;

  /// Overrides whether Local Storage configuration has already been completed.
  final bool? isLocalConfigured;
  final String? localServerLabel;
  final Future<void> Function()? onSwitchServer;
  final Future<LocalSetupCompletionResult?> Function(BuildContext context)?
  onConfigureLocalStorage;

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _obscurePassword = true;
  bool _isLoading = false;
  bool _switchingServer = false;
  bool _triggerShake = false;
  bool _showFieldErrors = false;
  bool _bannerPulse = false;
  LocalSetupCompletionResult? _lastSetupResult;
  Timer? _shakeTimer;
  Timer? _errorTimer;

  bool get _isLocalConfigured {
    if (_lastSetupResult != null) return true;
    if (widget.isLocalConfigured != null) return widget.isLocalConfigured!;
    return (widget.isLocalMode ?? AppBootstrap.isLocalMode) ||
        activeLocalDb != null;
  }

  void _nudgeLocalSetup() {
    setState(() => _bannerPulse = true);
    AppFeedback.toast(
      context,
      'Complete Local Storage setup at the top before signing in.',
      isError: true,
    );
    Future<void>.delayed(const Duration(milliseconds: 900), () {
      if (mounted) setState(() => _bannerPulse = false);
    });
  }

  Future<void> _openLocalSetup() async {
    if (_switchingServer || _isLoading) return;
    setState(() => _switchingServer = true);
    try {
      final result = widget.onConfigureLocalStorage != null
          ? await widget.onConfigureLocalStorage!(context)
          : await LocalStorageSetupDialog.show(context);
      if (result != null) {
        await AppModeStore.saveMode(AppMode.local);
        if (!mounted) return;
        setState(() {
          _lastSetupResult = result;
          _showFieldErrors = false;
          if ((result.prefillAdminUsername ?? '').isNotEmpty) {
            _emailController.text = result.prefillAdminUsername!;
          }
        });
        AppFeedback.success(
          context,
          'Local Storage configured! You can sign in now.',
        );
      }
    } catch (e) {
      if (mounted) AppFeedback.error(context, e);
    } finally {
      if (mounted) setState(() => _switchingServer = false);
    }
  }

  @override
  void dispose() {
    _shakeTimer?.cancel();
    _errorTimer?.cancel();
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  void _triggerErrorFeedback() {
    _shakeTimer?.cancel();
    _errorTimer?.cancel();
    setState(() {
      _triggerShake = true;
      _showFieldErrors = true;
    });
    _shakeTimer = Timer(const Duration(milliseconds: 500), () {
      if (mounted) setState(() => _triggerShake = false);
    });
    _errorTimer = Timer(const Duration(milliseconds: 1400), () {
      if (mounted) setState(() => _showFieldErrors = false);
    });
  }

  Future<void> _signIn({bool force = false}) async {
    if (_isLoading) return;
    if (!_isLocalConfigured) {
      _nudgeLocalSetup();
      return;
    }
    if (!force &&
        (_emailController.text.trim().isEmpty ||
            _passwordController.text.isEmpty)) {
      AppFeedback.toast(
        context,
        'Please enter username/email and password',
        isError: true,
      );
      _triggerErrorFeedback();
      return;
    }

    setState(() => _isLoading = true);
    try {
      await ref
          .read(authStateProvider.notifier)
          .signIn(
            _emailController.text.trim(),
            _passwordController.text,
            force: force,
          );
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _handleAlreadyLoggedIn() async {
    final p = LoginPalette.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        backgroundColor: p.isDark ? const Color(0xFF1A1512) : Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: BorderSide(color: p.cardBorder),
        ),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: AppColors.warning.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(
                Icons.devices_rounded,
                color: AppColors.warning,
                size: 22,
              ),
            ),
            const SizedBox(width: 10),
            Text(
              'Already Signed In',
              style: GoogleFonts.outfit(
                fontWeight: FontWeight.w700,
                fontSize: 17,
                color: p.ink,
              ),
            ),
          ],
        ),
        content: Text(
          'This account is already active on another device.\n\n'
          'Signing in here will end the session on that device.',
          style: GoogleFonts.outfit(
            fontSize: 13.5,
            height: 1.55,
            color: p.inkMuted,
          ),
        ),
        actionsPadding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(
              'Cancel',
              style: GoogleFonts.outfit(
                fontWeight: FontWeight.w600,
                color: p.inkMuted,
              ),
            ),
          ),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: p.brand,
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
            ),
            icon: const Icon(Icons.login_rounded, size: 16),
            label: Text(
              'Sign In Anyway',
              style: GoogleFonts.outfit(fontWeight: FontWeight.w700),
            ),
            onPressed: () => Navigator.pop(ctx, true),
          ),
        ],
      ),
    );

    if (confirmed == true && mounted) {
      await _signIn(force: true);
    }
  }

  String _getGreeting() {
    final hour = DateTime.now().hour;
    if (hour >= 5 && hour < 12) return 'Good morning';
    if (hour >= 12 && hour < 17) return 'Good afternoon';
    if (hour >= 17 && hour < 22) return 'Good evening';
    return 'Welcome back';
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final p = LoginPalette.fromBrightness(isDark);
    final isDesktop = MediaQuery.sizeOf(context).width > 850;
    final showTopFullWidthBanner =
        !isDesktop || MediaQuery.sizeOf(context).height >= 640;

    // The session guard logs the user out (inactive / another device) and
    // routes here — surface its reason as a top toast, then clear it.
    ref.listen(sessionKickProvider, (prev, next) {
      if (next != null && next.isNotEmpty) {
        AppFeedback.toast(context, next, isError: true);
        ref.read(sessionKickProvider.notifier).clear();
      }
    });

    ref.listen(authStateProvider, (prev, next) {
      if (next is AsyncError) {
        final err = next.error.toString();

        if (err == 'ALREADY_LOGGED_IN') {
          _handleAlreadyLoggedIn();
          return;
        }

        final lower = err.toLowerCase();
        final friendly =
            (lower.contains('inactive') ||
                lower.contains('deactivat') ||
                lower.contains('password') ||
                lower.contains('not found'))
            ? err
            : 'Login failed: $err';
        AppFeedback.toast(context, friendly, isError: true);
        _triggerErrorFeedback();
      }
    });

    return Scaffold(
      body: AmbientBackground(
        child: Column(
          children: [
            const RemoteServerStatusBanner(),
            if (showTopFullWidthBanner) _buildTopLocalStorageBanner(p, isDesktop),
            Expanded(
              child: Stack(
                children: [
                  if (isDesktop)
                    _buildDesktopLayout(
                      p,
                      inlineBanner: !showTopFullWidthBanner,
                    )
                  else
                    _buildMobileLayout(p),
                  Positioned(
                    top: 14,
                    right: 18,
                    child: SafeArea(
                      child: ThemeModePill(
                        isDark: isDark,
                        onToggle: () =>
                            ref.read(isDarkModeProvider.notifier).toggle(),
                      ).animate().fadeIn(delay: 250.ms, duration: 350.ms),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDesktopLayout(LoginPalette p, {bool inlineBanner = false}) {
    return SafeArea(
      child: Row(
        children: [
          Expanded(
            flex: 11,
            child: BrandIntroductionPanel(greeting: _getGreeting()),
          ),
          Expanded(
            flex: 9,
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(
                  horizontal: 36,
                  vertical: 20,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (inlineBanner) ...[
                      _buildTopLocalStorageBanner(p, false, inline: true),
                      const SizedBox(height: 16),
                    ],
                    _buildDesktopCard(p),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDesktopCard(LoginPalette p) {
    return Container(
      width: 450,
      constraints: const BoxConstraints(maxWidth: 450),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(30),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: p.isDark ? 0.55 : 0.12),
            blurRadius: 56,
            offset: const Offset(0, 24),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(30),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 28, sigmaY: 28),
          child: Container(
            decoration: BoxDecoration(
              color: p.cardBg,
              borderRadius: BorderRadius.circular(30),
              border: Border.all(color: p.cardBorder),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Luminous copper-amber top hairline sheen
                Container(
                  height: 2,
                  margin: const EdgeInsets.symmetric(horizontal: 56),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        Colors.transparent,
                        p.brand,
                        p.brandGold,
                        p.brandSecondary,
                        Colors.transparent,
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(38, 36, 38, 34),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: Column(
                          children: [
                            const RasaBhojanCrest(size: 58)
                                .animate()
                                .fadeIn(duration: 380.ms)
                                .scale(
                                  begin: const Offset(0.86, 0.86),
                                  curve: Curves.easeOutBack,
                                ),
                            const SizedBox(height: 16),
                            Text(
                              'Welcome back',
                              style: GoogleFonts.outfit(
                                fontSize: 26,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.4,
                                color: p.ink,
                              ),
                            ).animate().fadeIn(delay: 140.ms, duration: 380.ms),
                            const SizedBox(height: 5),
                            Text(
                              'Sign in to your RasaBhojan workspace',
                              textAlign: TextAlign.center,
                              style: GoogleFonts.outfit(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w500,
                                color: p.inkMuted,
                              ),
                            ).animate().fadeIn(delay: 200.ms, duration: 380.ms),
                          ],
                        ),
                      ),
                      const SizedBox(height: 30),
                      ..._buildFormBody(p),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    )
        .animate()
        .fadeIn(delay: 100.ms, duration: 420.ms)
        .moveY(begin: 16, end: 0, curve: Curves.easeOutCubic)
        .animate(target: _triggerShake ? 1 : 0)
        .shake(hz: 8, curve: Curves.easeInOutCubic, duration: 400.ms);
  }

  Widget _buildMobileLayout(LoginPalette p) {
    final greeting = _getGreeting();
    return LayoutBuilder(
      builder: (context, constraints) {
        return SingleChildScrollView(
          physics: const ClampingScrollPhysics(),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: Stack(
              children: [
                // Top curved terracotta-amber aroma hero
                MobileHeroBanner(greeting: greeting),

                // Overlapping rounded sign-in sheet pinned below hero
                Column(
                  children: [
                    SizedBox(height: 205 + MediaQuery.paddingOf(context).top),
                    Container(
                      width: double.infinity,
                      constraints: BoxConstraints(
                        minHeight:
                            (constraints.maxHeight -
                                    205 -
                                    MediaQuery.paddingOf(context).top)
                                .clamp(360.0, double.infinity),
                      ),
                      decoration: BoxDecoration(
                        color: p.isDark
                            ? const Color(0xFF14100E).withValues(alpha: 0.96)
                            : Colors.white,
                        borderRadius: const BorderRadius.vertical(
                          top: Radius.circular(30),
                        ),
                        border: Border(
                          top: BorderSide(color: p.cardBorder),
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(
                              alpha: p.isDark ? 0.45 : 0.14,
                            ),
                            blurRadius: 28,
                            offset: const Offset(0, -8),
                          ),
                        ],
                      ),
                      padding: EdgeInsets.fromLTRB(
                        24,
                        14,
                        24,
                        28 + MediaQuery.paddingOf(context).bottom,
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Center(
                            child: Container(
                              width: 40,
                              height: 4,
                              decoration: BoxDecoration(
                                color: p.cardBorder,
                                borderRadius: BorderRadius.circular(999),
                              ),
                            ),
                          ),
                          const SizedBox(height: 20),
                          Text(
                            'Sign in to RasaBhojan',
                            textAlign: TextAlign.center,
                            style: GoogleFonts.outfit(
                              fontSize: 22,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.3,
                              color: p.ink,
                            ),
                          ).animate().fadeIn(delay: 160.ms, duration: 360.ms),
                          const SizedBox(height: 4),
                          Text(
                            'Access your café counter & dining floor',
                            textAlign: TextAlign.center,
                            style: GoogleFonts.outfit(
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                              color: p.inkMuted,
                            ),
                          ).animate().fadeIn(delay: 220.ms, duration: 360.ms),
                          const SizedBox(height: 24),
                          ..._buildFormBody(p),
                        ],
                      ),
                    )
                        .animate(target: _triggerShake ? 1 : 0)
                        .shake(
                          hz: 8,
                          curve: Curves.easeInOutCubic,
                          duration: 400.ms,
                        ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildTopLocalStorageBanner(
    LoginPalette p,
    bool isDesktop, {
    bool inline = false,
  }) {
    final configured = _isLocalConfigured;
    final cfg = _lastSetupResult?.config ?? activeLocalDb?.config;
    final statusColor = configured ? AppColors.success : AppColors.warning;
    final details = _lastSetupResult?.statusSummary ??
        widget.localServerLabel ??
        (cfg != null
            ? '${cfg.host}:${cfg.port} / ${cfg.database}'
            : 'Click Configure Local Storage to connect MySQL, auto-create DB & tables if needed, and unlock Login.');

    return SafeArea(
      bottom: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          inline ? 0 : (isDesktop ? 28 : 12),
          inline ? 0 : 8,
          inline ? 0 : (isDesktop ? 28 : 12),
          0,
        ),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1080),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: p.cardBg,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: _bannerPulse
                      ? AppColors.primaryOrange
                      : statusColor.withValues(alpha: 0.48),
                  width: _bannerPulse ? 2 : 1.3,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: p.isDark ? 0.25 : 0.06),
                    blurRadius: 16,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                runSpacing: 8,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: statusColor.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Icon(
                          configured
                              ? Icons.check_circle_rounded
                              : Icons.storage_rounded,
                          color: statusColor,
                          size: 20,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Flexible(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              spacing: 6,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  configured
                                      ? 'Local Storage Configured'
                                      : 'Local Storage Configuration Required',
                                  style: GoogleFonts.outfit(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w800,
                                    color: p.ink,
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: statusColor.withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Text(
                                    configured ? 'Ready' : 'Not Configured',
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w800,
                                      color: statusColor,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 2),
                            Text(
                              details,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.outfit(
                                fontSize: 11.5,
                                color: p.inkMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  if (!kIsWeb || widget.onConfigureLocalStorage != null)
                    configured
                        ? OutlinedButton.icon(
                            onPressed: _switchingServer || _isLoading
                                ? null
                                : (widget.onSwitchServer != null
                                      ? () => widget.onSwitchServer!()
                                      : _openLocalSetup),
                            icon: const Icon(Icons.tune_rounded, size: 16),
                            label: const Text('Change Local Setup'),
                          )
                        : FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: AppColors.primaryOrange,
                            ),
                            onPressed: _switchingServer || _isLoading
                                ? null
                                : _openLocalSetup,
                            icon: const Icon(Icons.settings_rounded, size: 16),
                            label: const Text('Configure Local Storage'),
                          ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _buildFormBody(LoginPalette p) {
    final configured = _isLocalConfigured;
    final emailEmptyError =
        configured && _showFieldErrors && _emailController.text.trim().isEmpty;
    final passEmptyError =
        configured && _showFieldErrors && _passwordController.text.isEmpty;
    // Highlight both fields on credential mismatch when both are populated.
    final authErrorHighlight =
        configured && _showFieldErrors && !emailEmptyError && !passEmptyError;

    return [
      GestureDetector(
        onTap: configured ? null : _nudgeLocalSetup,
        behavior: HitTestBehavior.opaque,
        child: AbsorbPointer(
          absorbing: !configured,
          child: AnimatedOpacity(
            duration: const Duration(milliseconds: 220),
            opacity: configured ? 1.0 : 0.48,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!configured)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 14),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 9,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.warning.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: AppColors.warning.withValues(alpha: 0.35),
                        ),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.lock_outline_rounded,
                            size: 16,
                            color: AppColors.warning,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Finish Local Storage Setup above before signing in.',
                              style: GoogleFonts.outfit(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: p.ink,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                FocusableTextField(
                  controller: _emailController,
                  label: 'Username or Email',
                  prefixIcon: Icons.person_outline_rounded,
                  keyboardType: TextInputType.emailAddress,
                  textInputAction: TextInputAction.next,
                  hasError: emailEmptyError || authErrorHighlight,
                  suffixIcon: _emailController.text.isNotEmpty
                      ? IconButton(
                          icon: Icon(
                            Icons.clear_rounded,
                            size: 18,
                            color: p.inkMuted,
                          ),
                          onPressed: () =>
                              setState(() => _emailController.clear()),
                        )
                      : null,
                )
                    .animate()
                    .fadeIn(delay: 240.ms, duration: 380.ms)
                    .moveY(begin: 12, end: 0, curve: Curves.easeOutCubic),
                const SizedBox(height: 18),
                FocusableTextField(
                  controller: _passwordController,
                  label: 'Password',
                  prefixIcon: Icons.lock_outline_rounded,
                  obscureText: _obscurePassword,
                  textInputAction: TextInputAction.done,
                  onSubmitted: _isLoading ? null : (_) => _signIn(),
                  hasError: passEmptyError || authErrorHighlight,
                  suffixIcon: ExcludeFocus(
                    child: IconButton(
                      onPressed: () => setState(
                        () => _obscurePassword = !_obscurePassword,
                      ),
                      icon: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 180),
                        transitionBuilder: (child, anim) =>
                            ScaleTransition(scale: anim, child: child),
                        child: Icon(
                          _obscurePassword
                              ? Icons.visibility_off_outlined
                              : Icons.visibility_outlined,
                          key: ValueKey(_obscurePassword),
                          size: 20,
                          color: p.inkMuted,
                        ),
                      ),
                    ),
                  ),
                )
                    .animate()
                    .fadeIn(delay: 320.ms, duration: 380.ms)
                    .moveY(begin: 12, end: 0, curve: Curves.easeOutCubic),
                const SizedBox(height: 26),
                ScaleButton(
                  onTap: _signIn,
                  isLoading: _isLoading,
                  child: Text(
                    configured ? 'Sign In' : 'Sign In (Setup Required)',
                    style: GoogleFonts.outfit(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                      letterSpacing: 0.4,
                    ),
                  ),
                )
                    .animate()
                    .fadeIn(delay: 400.ms, duration: 380.ms)
                    .moveY(begin: 12, end: 0, curve: Curves.easeOutCubic),
              ],
            ),
          ),
        ),
      ),
      const SizedBox(height: 20),
      _buildLocalServerFooter(p),
      const SizedBox(height: 6),
      Center(
        child: Text(
          'Version ${AppConstants.appVersion}',
          style: GoogleFonts.outfit(
            fontSize: 11.5,
            fontWeight: FontWeight.w500,
            color: p.inkMuted,
          ),
        ),
      ),
      // Temporarily commented out while focusing on Local Storage configuration:
      // Center(
      //   child: Wrap(
      //     children: [
      //       Text('New here?'),
      //       TextButton(
      //         onPressed: () => Navigator.of(context).push(
      //           MaterialPageRoute(
      //             builder: (_) => const CompanyRegistrationScreen(),
      //           ),
      //         ),
      //         child: Text('Register your company'),
      //       ),
      //     ],
      //   ),
      // ),
    ];
  }

  Widget _buildLocalServerFooter(LoginPalette p) {
    final configured = _isLocalConfigured;
    final cfg = _lastSetupResult?.config ?? activeLocalDb?.config;
    final prefix = activeLocalServerMonitor != null
        ? 'Remote · '
        : (cfg != null ? 'Main · ' : '');
    final label = widget.localServerLabel ??
        (_lastSetupResult != null
            ? '${_lastSetupResult!.config.host}:${_lastSetupResult!.config.port} / ${_lastSetupResult!.config.database} (${_lastSetupResult!.device.code})'
            : (cfg != null
                  ? '$prefix${cfg.host}:${cfg.port} / ${cfg.database}'
                  : (configured ? 'Local server' : 'Local Storage: Not configured yet')));
    return Center(
      child: Wrap(
        alignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 4,
        children: [
          Icon(Icons.storage_rounded, size: 14, color: p.inkMuted),
          Text(
            label,
            style: GoogleFonts.outfit(fontSize: 12.5, color: p.inkMuted),
          ),
          if (!kIsWeb && configured)
            TextButton(
              onPressed: _switchingServer || _isLoading
                  ? null
                  : () async {
                      if (widget.onSwitchServer != null) {
                        setState(() => _switchingServer = true);
                        try {
                          await widget.onSwitchServer!();
                        } catch (e) {
                          if (mounted) AppFeedback.error(context, e);
                        } finally {
                          if (mounted) setState(() => _switchingServer = false);
                        }
                        return;
                      }
                      await _openLocalSetup();
                    },
              child: _switchingServer
                  ? SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(
                        strokeWidth: 1.8,
                        color: p.brand,
                      ),
                    )
                  : Text(
                      'Change server',
                      style: GoogleFonts.outfit(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: p.brand,
                      ),
                    ),
            ),
        ],
      ),
    ).animate().fadeIn(delay: 460.ms, duration: 380.ms);
  }
}
