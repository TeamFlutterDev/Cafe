import 'package:flutter/material.dart';
import 'dart:async';
import 'dart:ui';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'core/theme/app_colors.dart';
import 'core/constants/app_constants.dart';
import 'core/local/app_bootstrap.dart';
import 'core/widgets/app_image.dart';
import 'core/widgets/shell_notifications.dart';
import 'core/widgets/window_class.dart';
import 'core/widgets/schema_warning_banner.dart';
import 'features/sync/sync_screen.dart';
import 'features/sync/sync_widgets.dart';
import 'models/access.dart';
import 'models/models.dart';
import 'providers/providers.dart';
import 'features/pos/presentation/modern_pos_screen.dart';
import 'features/pos/presentation/quick_bill_screen.dart';
import 'features/pos/presentation/classic_pos_screen.dart';
import 'features/orders/tables_screen.dart';
import 'features/reports/bills_screen.dart';
import 'features/reports/sales_reports_screen.dart';
import 'features/register/cash_register_screen.dart';
import 'features/admin/presentation/company_master_screen.dart';
import 'features/admin/presentation/settings_screen.dart';
import 'features/admin/presentation/roles_access_screen.dart';
import 'features/admin/presentation/user_master_screen.dart';
import 'features/admin/presentation/item_master_screen.dart';
import 'features/admin/presentation/item_variant_screen.dart';
import 'features/admin/presentation/table_master_screen.dart';
import 'features/admin/presentation/category_section_master_screen.dart';
import 'features/admin/presentation/menu_timing_screen.dart';
import 'features/printing/ui/printing_screen.dart';
import 'features/printing/ui/print_queue_banner.dart';
import 'features/kitchen/kitchen_screen.dart';
import 'features/admin/presentation/my_profile_screen.dart';
import 'features/admin/presentation/stock/stock_dashboard_screen.dart';

/// The signed-in app shell (POS/Tables/Bills + admin nav) — rendered by the
/// `/` route once `AppRouter`'s redirect confirms a non-owner, authenticated
/// user. Login/owner-dashboard routing now lives in
/// `core/routing/app_router.dart`, not here.
class AuthenticatedShell extends ConsumerStatefulWidget {
  final UserProfile user;
  const AuthenticatedShell({super.key, required this.user});

  @override
  ConsumerState<AuthenticatedShell> createState() => AuthenticatedShellState();
}

class AuthenticatedShellState extends ConsumerState<AuthenticatedShell>
    with WidgetsBindingObserver {
  int _selectedNavIndex = 0;
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();

  // Periodically re-validates the session against the server so a deactivated /
  // force-logged-out / another-device login kicks this device to login quickly.
  Timer? _sessionTimer;
  static const _sessionCheckInterval = Duration(seconds: 20);

  // Wide-window nav: expanded (full panel) or collapsed (icon rail). The
  // choice is remembered across reloads.
  bool _navCollapsed = false;
  bool _navChangedLocally = false;
  static const _navCollapsedKey = 'nav_collapsed';
  static const double _navExpandedWidth = 300;
  static const double _navCollapsedWidth = 88;
  static const Duration _navAnimDuration = Duration(milliseconds: 300);


  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Check once right away, then on an interval.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(authStateProvider.notifier).validateSession();
    });
    _sessionTimer = Timer.periodic(
      _sessionCheckInterval,
      (_) => ref.read(authStateProvider.notifier).validateSession(),
    );
    unawaited(_loadNavCollapsed());
  }

  Future<void> _loadNavCollapsed() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getBool(_navCollapsedKey) ?? false;
    if (mounted && !_navChangedLocally && saved != _navCollapsed) {
      setState(() => _navCollapsed = saved);
    }
  }

  void _setNavCollapsed(bool collapsed) {
    _navChangedLocally = true;
    setState(() => _navCollapsed = collapsed);
    unawaited(
      SharedPreferences.getInstance().then(
        (prefs) => prefs.setBool(_navCollapsedKey, collapsed),
      ),
    );
  }

  void _toggleNav() => _setNavCollapsed(!_navCollapsed);

  /// Collapses the wide-window nav rail and closes any open left drawer so the
  /// main workspace has room when a right-side POS drawer opens.
  void collapseLeftNav() {
    if (_scaffoldKey.currentState?.isDrawerOpen ?? false) {
      _scaffoldKey.currentState?.closeDrawer();
    }
    if (!_navCollapsed) {
      _setNavCollapsed(true);
    }
  }

  @override
  void dispose() {
    _sessionTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Re-check the moment the app returns to the foreground.
    if (state == AppLifecycleState.resumed) {
      ref.read(authStateProvider.notifier).validateSession();
    }
  }

  @override
  Widget build(BuildContext context) {
    final selectedTheme = ref.watch(selectedUiThemeProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final user = widget.user;

    // What this user may open, from their role and own settings.
    final access = ref.watch(currentAccessProvider);

    final isWide = context.isWideWindow;

    final Widget posScreen;
    switch (selectedTheme) {
      case AppConstants.uiQuickBill:
        posScreen = const QuickBillScreen();
      case AppConstants.uiClassic:
        posScreen = const ClassicPosScreen();
      default:
        posScreen = const ModernPosScreen();
    }
    final modules = <_NavModule>[
      if (access.can('pos.view'))
        _NavModule(Icons.point_of_sale_rounded, 'POS Terminal', posScreen),
      if (access.can('tab.view'))
        _NavModule(
          Icons.table_restaurant_rounded,
          'Tables & KOT',
          TablesScreen(companyId: user.companyId),
        ),
      if (access.can('bill.view'))
        _NavModule(
          Icons.receipt_long_rounded,
          'Bills & History',
          BillsScreen(companyId: user.companyId),
        ),
      if (access.can('rep.view'))
        _NavModule(
          Icons.insights_rounded,
          'Reports',
          SalesReportsScreen(companyId: user.companyId),
        ),
      if (access.can('pos.view') ||
          access.can('bill.view') ||
          access.can('rep.view'))
        _NavModule(
          Icons.account_balance_wallet_rounded,
          'Cash Register',
          CashRegisterScreen(companyId: user.companyId),
        ),
      if (access.can('kit.view'))
        _NavModule(
          Icons.soup_kitchen_rounded,
          'Kitchen Monitor',
          KitchenScreen(companyId: user.companyId),
        ),
      ..._adminModules(access),
    ];
    if (AppBootstrap.isLocalMode) {
      modules.add(
        const _NavModule(
          Icons.sync_rounded,
          'Sync & Offline',
          SyncScreen(),
          section: 'ACCOUNT',
        ),
      );
    }
    // Admin masters and My Profile open inside the shell too, exactly like
    // the main modules, instead of being pushed as separate screens.
    modules.add(
      _NavModule(
        Icons.person_outline_rounded,
        'My Profile',
        MyProfileScreen(user: user),
        section: 'ACCOUNT',
      ),
    );

    final safeIndex = _selectedNavIndex.clamp(0, modules.length - 1);

    return NotificationListener<CollapseLeftNavNotification>(
      onNotification: (_) {
        collapseLeftNav();
        return true;
      },
      child: Scaffold(
        key: _scaffoldKey,
        drawer: isWide
            ? null
            : _buildNavPanel(
                context,
                isDark,
                safeIndex,
                modules,
                isPermanent: false,
              ),
        body: isWide
            ? _buildWideBody(context, isDark, safeIndex, modules)
            : LocalSyncShellBar(
                child: PrintQueueBanner(
                  child: SchemaWarningBanner(
                    child: _wrapMasterOfflineBanner(modules[safeIndex]),
                  ),
                ),
              ),
      ),
    );
  }

  /// Wide layout: the content's left inset jumps straight to the target width
  /// (one relayout), while the nav panel animates its own width on top — so
  /// the screen underneath never re-lays out per animation frame.
  Widget _buildWideBody(
    BuildContext context,
    bool isDark,
    int safeIndex,
    List<_NavModule> modules,
  ) {
    final target = _navCollapsed ? _navCollapsedWidth : _navExpandedWidth;
    return Stack(
      children: [
        Positioned.fill(
          left: target,
          child: LocalSyncShellBar(
            child: PrintQueueBanner(
              child: SchemaWarningBanner(
                child: _wrapMasterOfflineBanner(modules[safeIndex]),
              ),
            ),
          ),
        ),
        Positioned(
          left: 0,
          top: 0,
          bottom: 0,
          child: TweenAnimationBuilder<double>(
            tween: Tween<double>(end: target),
            duration: _navAnimDuration,
            curve: Curves.easeOutCubic,
            builder: (context, width, child) =>
                SizedBox(width: width, child: child),
            child: _buildNavPanel(
              context,
              isDark,
              safeIndex,
              modules,
              isPermanent: true,
            ),
          ),
        ),
      ],
    );
  }

  Widget _wrapMasterOfflineBanner(_NavModule module) {
    if (module.section != 'ADMIN MASTERS') return module.screen;
    return Column(
      children: [
        const LocalOfflineBanner(
          kind: OfflineBannerKind.warning,
          message:
              'Editing items, prices, users or tables needs the server connection.',
        ),
        Expanded(child: module.screen),
      ],
    );
  }

  /// Back-office master destinations visible for these permissions.
  List<_NavModule> _adminModules(Access access) {
    const section = 'ADMIN MASTERS';
    return [
      if (access.can('com.view'))
        const _NavModule(
          Icons.business_rounded,
          'Company Master',
          CompanyMasterScreen(),
          section: section,
        ),
      if (access.can('set.view'))
        const _NavModule(
          Icons.tune_rounded,
          'Settings',
          SettingsScreen(),
          section: section,
        ),
      if (access.can('tm.view'))
        const _NavModule(
          Icons.table_restaurant_rounded,
          'Table Master',
          TableMasterScreen(),
          section: section,
        ),
      if (access.can('cat.view'))
        const _NavModule(
          Icons.label_rounded,
          'Categories & Sections',
          CategorySectionMasterScreen(),
          section: section,
        ),
      if (access.can('mt.view'))
        const _NavModule(
          Icons.schedule_rounded,
          'Menu Timings',
          MenuTimingScreen(),
          section: section,
        ),
      if (access.can('prn.view'))
        const _NavModule(
          Icons.print_rounded,
          'Printing',
          PrintingScreen(),
          section: section,
        ),
      if (access.can('usr.view'))
        const _NavModule(
          Icons.people_alt_rounded,
          'User Master',
          UserMasterScreen(),
          section: section,
        ),
      if (access.can('usr.access'))
        _NavModule(
          Icons.admin_panel_settings_rounded,
          'Roles & Access',
          RolesAccessScreen(companyId: widget.user.companyId),
          section: section,
        ),
      if (access.can('itm.view'))
        const _NavModule(
          Icons.category_rounded,
          'Item Group',
          ItemMasterScreen(),
          section: section,
        ),
      if (access.can('itm.view'))
        const _NavModule(
          Icons.inventory_2_rounded,
          'Item Variant',
          ItemVariantScreen(),
          section: section,
        ),
      if (access.can('stk.view'))
        const _NavModule(
          Icons.warehouse_rounded,
          'Stock & Inventory',
          StockSectionScreen(),
          section: section,
        ),
    ];
  }

  /// Renders the app's navigation as either a slide-out [Drawer] (phones —
  /// [isPermanent] false) or a permanently visible side panel next to the
  /// body (desktop/web — [isPermanent] true). Both share one content tree so
  /// the nav never drifts between the two layouts.
  Widget _buildNavPanel(
    BuildContext context,
    bool isDark,
    int selectedIndex,
    List<_NavModule> modules, {
    required bool isPermanent,
  }) {
    final mediaQuery = MediaQuery.of(context);
    final isMobile = mediaQuery.size.width < 600;
    // A slide-out Drawer has its own local-history entry that Navigator.pop
    // closes; a permanent panel has none, so popping there would instead pop
    // the real screen underneath. Route every "close the nav" tap through
    // this so it's a no-op when the panel is permanent.
    void close() {
      if (!isPermanent) Navigator.pop(context);
    }

    final content = SafeArea(
      child: Container(
        margin: EdgeInsets.only(
          top: 12,
          bottom: 12,
          left: 12,
          right: isPermanent ? 12 : 0,
        ),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(28),
          border: Border.all(
            color: isDark
                ? Colors.white.withValues(alpha: 0.08)
                : Colors.black.withValues(alpha: 0.05),
            width: 1,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.15),
              blurRadius: 30,
              offset: const Offset(5, 5),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(28),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 25, sigmaY: 25),
            child: Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    isDark
                        ? const Color(0xFF1E1E1E).withValues(alpha: 0.8)
                        : Colors.white.withValues(alpha: 0.85),
                    isDark
                        ? const Color(0xFF121212).withValues(alpha: 0.9)
                        : Colors.white.withValues(alpha: 0.95),
                  ],
                ),
              ),
              child: isPermanent
                  ? AnimatedSwitcher(
                      duration: const Duration(milliseconds: 220),
                      switchInCurve: Curves.easeOut,
                      switchOutCurve: Curves.easeIn,
                      layoutBuilder: (current, previous) => Stack(
                        alignment: Alignment.topLeft,
                        children: [...previous, ?current],
                      ),
                      // Each layout keeps its final width while the panel
                      // animates, so nothing reflows or wraps mid-slide.
                      child: OverflowBox(
                        key: ValueKey(_navCollapsed),
                        alignment: Alignment.topLeft,
                        minWidth:
                            (_navCollapsed
                                ? _navCollapsedWidth
                                : _navExpandedWidth) -
                            24,
                        maxWidth:
                            (_navCollapsed
                                ? _navCollapsedWidth
                                : _navExpandedWidth) -
                            24,
                        child: _navCollapsed
                            ? _buildNavRail(isDark, selectedIndex, modules)
                            : _buildNavList(
                                context,
                                isDark,
                                selectedIndex,
                                modules,
                                close,
                                showToggle: true,
                              ),
                      ),
                    )
                  : _buildNavList(
                      context,
                      isDark,
                      selectedIndex,
                      modules,
                      close,
                    ),
            ),
          ),
        ),
      ),
    );

    if (isPermanent) return content;

    return Theme(
      data: Theme.of(context).copyWith(
        drawerTheme: const DrawerThemeData(
          backgroundColor: Colors.transparent,
          elevation: 0,
        ),
      ),
      child: Drawer(width: isMobile ? 260.0 : 280.0, child: content),
    );
  }

  /// Full nav: header + labelled, sectioned items.
  Widget _buildNavList(
    BuildContext context,
    bool isDark,
    int selectedIndex,
    List<_NavModule> modules,
    VoidCallback close, {
    bool showToggle = false,
  }) {
    return Column(
      children: [
        _buildDrawerUserHeader(isDark, showToggle: showToggle),
        Expanded(
          child: ListView(
            physics: const BouncingScrollPhysics(),
            padding: EdgeInsets.only(
              top: 8,
              bottom: MediaQuery.of(context).padding.bottom + 24,
            ),
            children: [
              for (final (i, m) in modules.indexed) ...[
                if (i == 0 || modules[i - 1].section != m.section) ...[
                  if (i > 0) const SizedBox(height: 12),
                  _buildDrawerSection(m.section, isDark),
                ],
                _buildDrawerItem(
                  m.icon,
                  m.label,
                  () {
                    setState(() => _selectedNavIndex = i);
                    close();
                  },
                  isDark,
                  isSelected: selectedIndex == i,
                ),
              ],
              _buildDrawerItem(
                Icons.logout_rounded,
                'Logout',
                () => ref.read(authStateProvider.notifier).signOut(),
                isDark,
                isError: true,
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// Collapsed nav: icon-only rail with tooltips; sections become dividers.
  Widget _buildNavRail(
    bool isDark,
    int selectedIndex,
    List<_NavModule> modules,
  ) {
    final divider = Container(
      height: 1,
      margin: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      color: isDark
          ? Colors.white.withValues(alpha: 0.08)
          : Colors.black.withValues(alpha: 0.06),
    );
    return Column(
      children: [
        Padding(
          padding: EdgeInsets.only(
            top: MediaQuery.of(context).padding.top + 16,
            bottom: 12,
          ),
          child: Column(
            children: [
              _buildLogoMark(),
              const SizedBox(height: 14),
              _buildNavToggle(isDark),
              const SizedBox(height: 14),
              Tooltip(
                message: widget.user.fullName,
                child: _buildUserAvatar(40),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView(
            physics: const BouncingScrollPhysics(),
            padding: EdgeInsets.only(
              bottom: MediaQuery.of(context).padding.bottom + 24,
            ),
            children: [
              for (final (i, m) in modules.indexed) ...[
                if (i == 0 || modules[i - 1].section != m.section) divider,
                _buildRailItem(
                  m.icon,
                  m.label,
                  () => setState(() => _selectedNavIndex = i),
                  isDark,
                  isSelected: selectedIndex == i,
                ),
              ],
              divider,
              _buildRailItem(
                Icons.logout_rounded,
                'Logout',
                () => ref.read(authStateProvider.notifier).signOut(),
                isDark,
                isError: true,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildRailItem(
    IconData icon,
    String title,
    VoidCallback onTap,
    bool isDark, {
    bool isError = false,
    bool isSelected = false,
  }) {
    final activeColor = isDark
        ? AppColors.primaryAmber
        : AppColors.primaryOrange;
    final color = isError
        ? AppColors.error
        : (isSelected
              ? activeColor
              : (isDark ? AppColors.textWhiteMuted : AppColors.textDarkMuted));
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Center(
        child: Tooltip(
          message: title,
          waitDuration: const Duration(milliseconds: 250),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(14),
              hoverColor: activeColor.withValues(alpha: 0.08),
              splashColor: activeColor.withValues(alpha: 0.12),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                width: 48,
                height: 44,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  color: isSelected
                      ? activeColor.withValues(alpha: 0.12)
                      : Colors.transparent,
                ),
                child: Icon(icon, size: 20, color: color),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Tinted square button that expands / collapses the wide-window nav.
  Widget _buildNavToggle(bool isDark) {
    final accent = isDark ? AppColors.primaryAmber : AppColors.primaryOrange;
    final radius = BorderRadius.circular(10);
    return Tooltip(
      message: _navCollapsed ? 'Expand menu' : 'Collapse menu',
      child: Material(
        color: accent.withValues(alpha: 0.1),
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(color: accent.withValues(alpha: 0.35)),
        ),
        child: InkWell(
          borderRadius: radius,
          onTap: _toggleNav,
          hoverColor: accent.withValues(alpha: 0.12),
          splashColor: accent.withValues(alpha: 0.2),
          child: SizedBox(
            width: 34,
            height: 34,
            child: Icon(
              _navCollapsed
                  ? Icons.keyboard_double_arrow_right_rounded
                  : Icons.keyboard_double_arrow_left_rounded,
              size: 18,
              color: accent,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLogoMark() {
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [AppColors.primaryAmber, AppColors.primaryOrange],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
            color: AppColors.primaryOrange.withValues(alpha: 0.3),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: const Icon(
        Icons.restaurant_rounded,
        color: Colors.white,
        size: 18,
      ),
    );
  }

  Widget _buildUserAvatar(double size) {
    final user = widget.user;
    final initials = user.fullName.isNotEmpty
        ? user.fullName
              .split(' ')
              .take(2)
              .map((w) => w.isNotEmpty ? w[0] : '')
              .join()
              .toUpperCase()
        : '?';
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          color: AppColors.primaryOrange.withValues(alpha: 0.5),
          width: 1.5,
        ),
      ),
      child: ClipOval(
        child: AppImage(
          url: user.avatarUrl,
          fit: BoxFit.cover,
          fallback: _initialsAvatar(initials),
        ),
      ),
    );
  }

  String _formatDateTime(DateTime dt) {
    final local = dt.toLocal();
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    final h = local.hour % 12 == 0 ? 12 : local.hour % 12;
    final m = local.minute.toString().padLeft(2, '0');
    final ampm = local.hour < 12 ? 'AM' : 'PM';
    return '${months[local.month - 1]} ${local.day}, ${local.year}  $h:$m $ampm';
  }

  Widget _buildDrawerUserHeader(bool isDark, {bool showToggle = false}) {
    final user = widget.user;

    return Container(
      width: double.infinity,
      padding: EdgeInsets.only(
        top: MediaQuery.of(context).padding.top + 16,
        left: 20,
        right: 20,
        bottom: 16,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _buildLogoMark(),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Rasabhojan',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.outfit(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    color: isDark ? Colors.white : AppColors.textDark,
                    letterSpacing: -0.5,
                  ),
                ),
              ),
              if (showToggle) ...[
                const SizedBox(width: 8),
                _buildNavToggle(isDark),
              ],
            ],
          ),
          const SizedBox(height: 24),
          // User Profile Row
          Row(
            children: [
              _buildUserAvatar(44),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      user.fullName,
                      style: GoogleFonts.inter(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: isDark ? Colors.white : AppColors.textDark,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        Text(
                          user.role.toUpperCase(),
                          style: GoogleFonts.inter(
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                            color: AppColors.primaryOrange,
                            letterSpacing: 0.5,
                          ),
                        ),
                        if (user.lastLogin != null) ...[
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _formatDateTime(user.lastLogin!),
                              style: GoogleFonts.inter(
                                fontSize: 9,
                                color: isDark
                                    ? AppColors.textWhiteMuted
                                    : AppColors.textDarkMuted,
                                fontWeight: FontWeight.w500,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _initialsAvatar(String initials) => Container(
    decoration: const BoxDecoration(
      gradient: LinearGradient(
        colors: [AppColors.primaryAmber, AppColors.primaryOrange],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ),
    ),
    child: Center(
      child: Text(
        initials,
        style: GoogleFonts.inter(
          fontSize: 16,
          fontWeight: FontWeight.w700,
          color: Colors.white,
        ),
      ),
    ),
  );
  Widget _buildDrawerSection(String title, bool isDark) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 8),
      child: Text(
        title.toUpperCase(),
        style: GoogleFonts.inter(
          fontSize: 10,
          fontWeight: FontWeight.w800,
          color: isDark
              ? AppColors.textWhiteMuted.withValues(alpha: 0.5)
              : AppColors.textDarkMuted.withValues(alpha: 0.5),
          letterSpacing: 1.5,
        ),
      ),
    );
  }

  Widget _buildDrawerItem(
    IconData icon,
    String title,
    VoidCallback onTap,
    bool isDark, {
    bool isError = false,
    bool isSelected = false,
  }) {
    final activeColor = isDark
        ? AppColors.primaryAmber
        : AppColors.primaryOrange;
    final contentColor = isError
        ? AppColors.error
        : (isSelected
              ? activeColor
              : (isDark ? AppColors.textWhiteMuted : AppColors.textDarkMuted));

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          hoverColor: activeColor.withValues(alpha: 0.05),
          splashColor: activeColor.withValues(alpha: 0.1),
          highlightColor: activeColor.withValues(alpha: 0.05),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              color: isSelected
                  ? activeColor.withValues(alpha: 0.08)
                  : Colors.transparent,
            ),
            child: Stack(
              children: [
                if (isSelected)
                  Positioned(
                    left: 0,
                    top: 10,
                    bottom: 10,
                    child: Container(
                      width: 3,
                      decoration: BoxDecoration(
                        color: activeColor,
                        borderRadius: const BorderRadius.horizontal(
                          right: Radius.circular(4),
                        ),
                      ),
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  child: Row(
                    children: [
                      Icon(icon, size: 20, color: contentColor),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Text(
                          title,
                          style: GoogleFonts.inter(
                            fontSize: 14,
                            fontWeight: isSelected
                                ? FontWeight.w600
                                : FontWeight.w500,
                            color: isError
                                ? AppColors.error
                                : (isSelected
                                      ? (isDark
                                            ? Colors.white
                                            : AppColors.textDark)
                                      : (isDark
                                            ? AppColors.textWhiteMuted
                                            : AppColors.textDarkMuted)),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _NavModule {
  final IconData icon;
  final String label;
  final Widget screen;
  final String section;
  const _NavModule(
    this.icon,
    this.label,
    this.screen, {
    this.section = 'NAVIGATION',
  });
}
