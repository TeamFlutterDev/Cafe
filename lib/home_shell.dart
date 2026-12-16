import 'package:flutter/material.dart';
import 'dart:async';
import 'dart:ui';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'core/theme/app_colors.dart';
import 'core/constants/app_constants.dart';
import 'core/utils/api_helper.dart';
import 'core/local/app_bootstrap.dart';
import 'core/local/local_connectivity.dart';
import 'core/local/local_media_store.dart';
import 'core/local/onboarding_store.dart';
import 'core/local/offline_sync_models.dart';
import 'core/local/sync_engine.dart';
import 'features/dashboard/dashboard_screen.dart';
import 'features/onboarding/first_login_promo_screen.dart';
import 'features/onboarding/onboarding_banner.dart';
import 'features/onboarding/onboarding_guide_provider.dart';
import 'features/onboarding/onboarding_style.dart';
import 'features/onboarding/pos_empty_menu.dart';
import 'features/setup/local_storage_setup_dialog.dart';
import 'core/widgets/app_image.dart';
import 'core/widgets/shell_notifications.dart';
import 'core/widgets/window_class.dart';
import 'core/widgets/schema_warning_banner.dart';
import 'features/sync/sync_screen.dart';
import 'features/sync/sync_widgets.dart';
import 'core/access/no_access_view.dart';
import 'models/access.dart';
import 'models/models.dart';
import 'providers/cash_register_provider.dart';
import 'providers/inventory_providers.dart';
import 'providers/providers.dart';
import 'providers/report_provider.dart';
import 'features/printing/printing_providers.dart';
import 'features/pos/presentation/modern_pos_screen.dart';
import 'features/pos/presentation/quick_bill_screen.dart';
import 'features/pos/presentation/classic_pos_screen.dart';
import 'features/orders/tables_screen.dart';
import 'features/cash_counter/cash_counter_screen.dart';
import 'features/reports/bills_screen.dart';
import 'features/reports/sales_reports_screen.dart';
import 'features/register/cash_register_screen.dart';
import 'features/admin/presentation/company_master_screen.dart';
import 'features/admin/presentation/settings_screen.dart';
import 'features/admin/presentation/roles_access_screen.dart';
import 'features/admin/presentation/user_master_screen.dart';
import 'features/admin/presentation/hsn_master_screen.dart';
import 'features/admin/presentation/item_master_screen.dart';
import 'features/admin/presentation/item_variant_screen.dart';
import 'features/admin/presentation/table_master_screen.dart';
import 'features/admin/presentation/category_section_master_screen.dart';
import 'features/admin/presentation/buffet_master_screen.dart';
import 'features/admin/presentation/widgets/database_update_button.dart';
import 'features/admin/presentation/widgets/local_schema_update_dialog.dart';
import 'features/printing/ui/printing_screen.dart';
import 'features/printing/ui/print_queue_banner.dart';
import 'features/kitchen/kitchen_screen.dart';
import 'features/admin/presentation/my_profile_screen.dart';
import 'features/admin/presentation/stock/stock_dashboard_screen.dart';
import 'features/employees/presentation/employee_hr_hub_screen.dart';
import 'features/employees/presentation/staff_self_checkin_screen.dart';
import 'features/employees/widgets/top_attendance_bar.dart';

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
  String _selectedId = 'pos';
  String? _expandedGroupId = 'pos-service';
  String? _openFlyoutGroupId;
  Timer? _flyoutCloseTimer;
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();

  // Periodically re-validates the session against the server so a deactivated /
  // force-logged-out / another-device login kicks this device to login quickly.
  Timer? _sessionTimer;
  static const _sessionCheckInterval = Duration(seconds: 20);
  SyncEngine? _boundSyncEngine;
  LocalServerMonitor? _boundServerMonitor;
  bool _prefetchedMedia = false;

  // Wide-window nav: expanded (full panel) or collapsed (icon rail). The
  // choice is remembered across reloads.
  bool _navCollapsed = false;
  bool _navChangedLocally = false;
  bool _signingOut = false;
  bool _showPromoOverlay = false;

  /// Null for staff, and for an admin whose setup guide is not showing.
  OnboardingGuide? _guide;
  final ValueNotifier<bool> _openSchemaUpdateRequest = ValueNotifier<bool>(false);
  final ValueNotifier<String?> _openRecipeVariantRequest =
      ValueNotifier<String?>(null);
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
    _bindSyncEngine();
    AppBootstrap.syncEngineNotifier.addListener(_bindSyncEngine);
    _bindServerMonitor();
    AppBootstrap.serverMonitorNotifier.addListener(_bindServerMonitor);
    AppBootstrap.setupRequested.addListener(_onServerChangeRequested);
    unawaited(_loadNavCollapsed());
    unawaited(_checkFirstLoginPromo());
  }

  Future<void> _checkFirstLoginPromo() async {
    final shouldShow = await OnboardingStore.consumeFirstLoginPromoIfNeeded(
      companyId: widget.user.companyId,
      isAdmin: widget.user.role == 'admin',
    );
    if (shouldShow && mounted) {
      setState(() => _showPromoOverlay = true);
    }
  }

  void _onServerChangeRequested() {
    if (!mounted) return;
    unawaited(() async {
      final result = await LocalStorageSetupDialog.show(context);
      if (result != null && mounted) {
        await ref.read(authStateProvider.notifier).signOut(clearRemote: false);
      }
    }());
  }

  void _updateDatabase() {
    final db = activeLocalDb;
    if (db == null) return;
    if (!ref.read(currentAccessProvider).can('set.view')) {
      AppFeedback.warn(context, 'Ask an admin to update the local database.');
      return;
    }
    unawaited(LocalSchemaUpdateDialog.updateActive(context, db));
  }

  void _bindServerMonitor() {
    final next = AppBootstrap.serverMonitorNotifier.value;
    if (identical(next, _boundServerMonitor)) return;
    _boundServerMonitor?.reconnectVersion.removeListener(
      _onRemoteServerReconnected,
    );
    _boundServerMonitor = next;
    _boundServerMonitor?.reconnectVersion.addListener(
      _onRemoteServerReconnected,
    );
  }

  void _onRemoteServerReconnected() {
    if (!mounted) return;
    final cid = widget.user.companyId;
    ref.invalidate(tablesProvider(cid));
    ref.invalidate(activeKotsProvider(cid));
    ref.invalidate(billsProvider(cid));
    ref.invalidate(itemGroupsProvider(cid));
    ref.invalidate(allItemsProvider(cid));
    ref.invalidate(itemCategoriesProvider(cid));
    ref.invalidate(menuTimingProvider(cid));
    ref.invalidate(sessionItemClosuresProvider(cid));
    ref.invalidate(companySettingsProvider(cid));
    ref.invalidate(companyProvider(cid));
    ref.invalidate(companyUsersProvider(cid));
    ref.invalidate(rawMaterialsProvider(cid));
    ref.invalidate(companyRecipesProvider(cid));
    ref.invalidate(currentStockProvider(cid));
    ref.invalidate(printersProvider(cid));
    ref.invalidate(printSetupProvider(cid));
    if (ref.exists(reportProvider(cid))) {
      unawaited(ref.read(reportProvider(cid).notifier).fetchReport());
    }
    if (ref.exists(cashRegisterProvider(cid))) {
      unawaited(ref.read(cashRegisterProvider(cid).notifier).load());
    }
    unawaited(ref.read(authStateProvider.notifier).validateSession());
  }

  void _bindSyncEngine() {
    final next = AppBootstrap.syncEngineNotifier.value;
    if (identical(next, _boundSyncEngine)) return;
    _boundSyncEngine?.masterVersion.removeListener(_onMasterSyncChanged);
    _boundSyncEngine = next;
    _boundSyncEngine?.masterVersion.addListener(_onMasterSyncChanged);
  }

  void _onMasterSyncChanged() {
    if (!mounted) return;
    final cid = widget.user.companyId;
    ref.invalidate(itemGroupsProvider(cid));
    ref.invalidate(itemCategoriesProvider(cid));
    ref.invalidate(menuTimingProvider(cid));
    ref.invalidate(sessionItemClosuresProvider(cid));
    ref.invalidate(companySettingsProvider(cid));
    ref.invalidate(companyProvider(cid));
    ref.invalidate(companyUsersProvider(cid));
    ref.invalidate(rawMaterialsProvider(cid));
    ref.invalidate(companyRecipesProvider(cid));
    ref.invalidate(printersProvider(cid));
    ref.invalidate(printSetupProvider(cid));
    _prefetchedMedia = false;
  }

  static const int _localMediaPrefetchCap = 200;

  void _maybePrefetchLocalMedia(List<Item> items, Company? company) {
    if (_prefetchedMedia ||
        !AppBootstrap.isLocalMode ||
        company == null ||
        !company.showItemImages) {
      return;
    }
    _prefetchedMedia = true;
    final urls = <String>{
      for (final item in items) ...[
        if (item.imageUrl != null) item.imageUrl!,
        for (final v in item.variants)
          if (v.imageUrl != null) v.imageUrl!,
      ],
    };
    if (urls.isEmpty) return;
    unawaited(
      LocalMediaStore.prefetchUrls(
        urls,
        offlineDb: activeOfflineDb,
        localDb: activeLocalDb,
        maxFetch: _localMediaPrefetchCap,
        batchDelay: const Duration(milliseconds: 30),
      ),
    );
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
    _flyoutCloseTimer?.cancel();
    setState(() {
      _navCollapsed = collapsed;
      _openFlyoutGroupId = null;
    });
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
    _flyoutCloseTimer?.cancel();
    _openSchemaUpdateRequest.dispose();
    _openRecipeVariantRequest.dispose();
    AppBootstrap.syncEngineNotifier.removeListener(_bindSyncEngine);
    _boundSyncEngine?.masterVersion.removeListener(_onMasterSyncChanged);
    AppBootstrap.serverMonitorNotifier.removeListener(_bindServerMonitor);
    AppBootstrap.setupRequested.removeListener(_onServerChangeRequested);
    _boundServerMonitor?.reconnectVersion.removeListener(
      _onRemoteServerReconnected,
    );
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Re-check connectivity and session the moment the app returns to focus;
    // pause idle background probes when backgrounded to save mobile battery.
    if (state == AppLifecycleState.resumed) {
      activeLocalServerMonitor?.resume();
      ref.read(authStateProvider.notifier).validateSession();
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.hidden) {
      activeLocalServerMonitor?.pause();
    }
  }

  void _selectNavItem(String id, {String? groupId, VoidCallback? closeDrawer}) {
    _flyoutCloseTimer?.cancel();
    setState(() {
      _selectedId = id;
      if (groupId != null) {
        _expandedGroupId = groupId;
      }
      _openFlyoutGroupId = null;
    });
    closeDrawer?.call();
  }

  void _toggleAccordionGroup(String groupId) {
    setState(() {
      _expandedGroupId = _expandedGroupId == groupId ? null : groupId;
    });
  }

  void _openFlyout(String groupId) {
    _flyoutCloseTimer?.cancel();
    if (_openFlyoutGroupId != groupId) {
      setState(() => _openFlyoutGroupId = groupId);
    }
  }

  void _scheduleCloseFlyout() {
    _flyoutCloseTimer?.cancel();
    _flyoutCloseTimer = Timer(const Duration(milliseconds: 160), () {
      if (mounted && _openFlyoutGroupId != null) {
        setState(() => _openFlyoutGroupId = null);
      }
    });
  }

  void _toggleFlyoutTap(String groupId) {
    _flyoutCloseTimer?.cancel();
    setState(() {
      _openFlyoutGroupId = _openFlyoutGroupId == groupId ? null : groupId;
    });
  }

  void _dismissFlyout() {
    _flyoutCloseTimer?.cancel();
    if (_openFlyoutGroupId != null) {
      setState(() => _openFlyoutGroupId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final selectedTheme = ref.watch(selectedUiThemeProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final user = widget.user;
    if (AppBootstrap.isLocalMode) {
      ref.listen<AsyncValue<List<Item>>>(
        itemGroupsProvider(user.companyId),
        (_, next) {
          final items = next.value;
          final company = ref.read(companyProvider(user.companyId)).value;
          if (items != null) _maybePrefetchLocalMedia(items, company);
        },
      );
      ref.listen<AsyncValue<Company?>>(
        companyProvider(user.companyId),
        (_, next) {
          final company = next.value;
          final items = ref.read(itemGroupsProvider(user.companyId)).value;
          if (items != null) _maybePrefetchLocalMedia(items, company);
        },
      );
    }

    // What this user may open, from their role and own settings.
    final access = ref.watch(currentAccessProvider);

    final isWide = context.isWideWindow;

    // Watching it here keeps the guide's choices until sign-out.
    _guide = user.role == 'admin'
        ? ref.watch(onboardingGuideProvider(user.companyId))
        : null;

    final Widget posScreen;
    switch (selectedTheme) {
      case AppConstants.uiQuickBill:
        posScreen = const QuickBillScreen();
      case AppConstants.uiClassic:
        posScreen = const ClassicPosScreen();
      default:
        posScreen = const ModernPosScreen();
    }

    final groups = _buildNavGroups(
      user,
      access,
      posScreen,
      gstRegistered:
          ref.watch(companyProvider(user.companyId)).value?.hasGst ?? false,
    );
    final profileItem = _NavItem(
      id: 'profile',
      icon: Icons.person_outline_rounded,
      label: 'My Profile',
      screen: MyProfileScreen(user: user),
    );
    final selfCheckInItem = _NavItem(
      id: 'staff-checkin',
      icon: Icons.access_time_filled_rounded,
      label: 'My Check-In',
      screen: StaffSelfCheckInScreen(user: user),
    );
    final resolved = _resolveSelection(groups, profileItem, selfCheckInItem);

    return NotificationListener<CollapseLeftNavNotification>(
      onNotification: (_) {
        collapseLeftNav();
        return true;
      },
      child: NotificationListener<OpenSyncNotification>(
        onNotification: (_) {
          showSyncQueueDialog(context);
          return true;
        },
        child: NotificationListener<OpenStockRecipeNotification>(
          onNotification: (n) {
            if (!access.can('stk.view')) return false;
            _openRecipeVariantRequest.value = n.variantId;
            _selectNavItem('stock', groupId: 'menu-stock');
            n.handled = true;
            return true;
          },
          child: NotificationListener<OpenLocalSchemaUpdateNotification>(
            onNotification: (_) {
              if (!access.can('set.view')) {
                AppFeedback.warn(
                  context,
                  'Ask an admin to update the local database in Settings.',
                );
                return true;
              }
              _openSchemaUpdateRequest.value = true;
              _selectNavItem('settings', groupId: 'store-admin');
              return true;
            },
            child: Stack(
              children: [
                Scaffold(
                  key: _scaffoldKey,
                  drawer: isWide
                      ? null
                      : _buildNavPanel(
                          context,
                          isDark,
                          resolved.item.id,
                          resolved.groupId,
                          groups,
                          isPermanent: false,
                        ),
                  body: isWide
                      ? _buildWideBody(
                          context,
                          isDark,
                          resolved.item,
                          resolved.groupId,
                          groups,
                        )
                      : DatabaseUpdateBar(
                          onPressed: _updateDatabase,
                          child: LocalSyncShellBar(
                            child: PrintQueueBanner(
                              child: SchemaWarningBanner(
                                child: _wrapMasterOfflineBanner(resolved.item),
                              ),
                            ),
                          ),
                        ),
                ),
                if (_showPromoOverlay)
                  Positioned.fill(
                    child: FirstLoginPromoOverlay(
                      onFinish: () {
                        if (mounted) setState(() => _showPromoOverlay = false);
                      },
                    ),
                  ),
              ],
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
    _NavItem activeItem,
    String? activeGroupId,
    List<_NavGroup> groups,
  ) {
    final target = _navCollapsed ? _navCollapsedWidth : _navExpandedWidth;
    return Stack(
      children: [
        Positioned.fill(
          left: target,
          child: DatabaseUpdateBar(
            onPressed: _updateDatabase,
            child: LocalSyncShellBar(
              child: PrintQueueBanner(
                child: SchemaWarningBanner(
                  child: _wrapMasterOfflineBanner(activeItem),
                ),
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
              activeItem.id,
              activeGroupId,
              groups,
              isPermanent: true,
            ),
          ),
        ),
      ],
    );
  }

  Widget _wrapMasterOfflineBanner(_NavItem item) {
    final isAdmin = widget.user.role == 'admin';
    final companyId = widget.user.companyId;
    final guided = _guide != null;
    // The shell's own context: the Scaffold below hides the keyboard inset.
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;

    void open(String id, {String? groupId}) =>
        _selectNavItem(id, groupId: groupId);

    final screen = item.id == 'pos'
        ? PosMenuGate(
            companyId: companyId,
            isAdmin: isAdmin,
            onNavigateToSection: open,
            onSignOut: () =>
                unawaited(ref.read(authStateProvider.notifier).signOut()),
            child: item.screen,
          )
        : item.screen;

    return LayoutBuilder(
      builder: (context, box) {
        // The guide scrolls inside its share so the screen stays usable.
        final share = keyboardOpen ? 0.0 : (box.maxWidth < 600 ? 0.45 : 0.62);
        return Column(
          children: [
            if (isAdmin)
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: box.maxHeight * share),
                child: SingleChildScrollView(
                  child: SafeArea(
                    top: guided,
                    bottom: false,
                    child: WorkspaceOnboardingBanner(
                      companyId: companyId,
                      onNavigateToSection: open,
                      onWatchPromo: () =>
                          setState(() => _showPromoOverlay = true),
                    ),
                  ),
                ),
              ),
            if (item.isMaster)
              const LocalOfflineBanner(
                kind: OfflineBannerKind.warning,
                message:
                    'Editing items, prices, users or tables needs the server connection.',
              ),
            if (item.id != 'no-access')
              EmployeeAttendanceTopBar(
                user: widget.user,
                onOpenHrHub: ref.read(currentAccessProvider).can('hr.view')
                    ? () => open('employees-hr', groupId: 'store-admin')
                    : null,
                onOpenSelfCheckIn: () => open('staff-checkin'),
              ),
            Expanded(
              child: MediaQuery.removePadding(
                context: context,
                removeTop: guided,
                child: screen,
              ),
            ),
            if (isAdmin)
              GuideNextStep(
                companyId: companyId,
                section: item.id,
                onNavigateToSection: open,
              ),
          ],
        );
      },
    );
  }

  ({ _NavItem item, String? groupId }) _resolveSelection(
    List<_NavGroup> groups,
    _NavItem profileItem,
    _NavItem selfCheckInItem,
  ) {
    if (_selectedId == profileItem.id) {
      return (item: profileItem, groupId: null);
    }
    if (_selectedId == selfCheckInItem.id) {
      return (item: selfCheckInItem, groupId: null);
    }
    for (final g in groups) {
      for (final it in g.items) {
        if (it.id == _selectedId) {
          return (item: it, groupId: g.id);
        }
      }
    }
    if (groups.isNotEmpty) {
      return (item: groups.first.items.first, groupId: groups.first.id);
    }
    return (
      item: const _NavItem(
        id: 'no-access',
        icon: Icons.lock_outline_rounded,
        label: 'No access',
        screen: NoAccessView(),
      ),
      groupId: null,
    );
  }

  /// Four domain-grouped navigation modules filtered by user permissions.
  List<_NavGroup> _buildNavGroups(
    UserProfile user,
    Access access,
    Widget posScreen, {
    required bool gstRegistered,
  }) {
    final allGroups = <_NavGroup>[
      _NavGroup(
        id: 'pos-service',
        name: 'POS & Service',
        shortLabel: 'Service',
        subtitle: 'Counter, Tables & KDS',
        icon: Icons.point_of_sale_rounded,
        items: [
          if (access.can('dash.view'))
            _NavItem(
              id: 'dashboard',
              icon: Icons.dashboard_rounded,
              label: 'Dashboard',
              screen: DashboardScreen(companyId: user.companyId),
            ),
          if (access.can('pos.view'))
            _NavItem(
              id: 'pos',
              icon: Icons.point_of_sale_rounded,
              label: 'POS Terminal',
              screen: posScreen,
            ),
          if (access.can('tab.view'))
            _NavItem(
              id: 'tables',
              icon: Icons.table_restaurant_rounded,
              label: 'Tables & KOT',
              screen: TablesScreen(companyId: user.companyId),
            ),
          if (access.can('cc.view'))
            _NavItem(
              id: 'cash-counter',
              icon: Icons.countertops_rounded,
              label: 'Cash Counter',
              screen: CashCounterScreen(companyId: user.companyId),
            ),
          if (access.can('kit.view'))
            _NavItem(
              id: 'kitchen',
              icon: Icons.soup_kitchen_rounded,
              label: 'Kitchen Monitor',
              screen: KitchenScreen(companyId: user.companyId),
            ),
        ],
      ),
      _NavGroup(
        id: 'sales-accounts',
        name: 'Sales & Accounts',
        shortLabel: 'Accounts',
        subtitle: 'Bills, Cash & Reports',
        icon: Icons.receipt_long_rounded,
        items: [
          if (access.can('bill.view'))
            _NavItem(
              id: 'bills',
              icon: Icons.receipt_long_rounded,
              label: 'Bills & History',
              screen: BillsScreen(companyId: user.companyId),
            ),
          if (access.can('pos.view') ||
              access.can('bill.view') ||
              access.can('rep.view'))
            _NavItem(
              id: 'cash',
              icon: Icons.account_balance_wallet_rounded,
              label: 'Cash Register',
              screen: CashRegisterScreen(companyId: user.companyId),
            ),
          if (access.can('rep.view'))
            _NavItem(
              id: 'reports',
              icon: Icons.insights_rounded,
              label: 'Sales Reports',
              screen: SalesReportsScreen(companyId: user.companyId),
            ),
        ],
      ),
      _NavGroup(
        id: 'menu-stock',
        name: 'Menu & Stock',
        shortLabel: 'Catalog',
        subtitle: 'Items, Timings & Inventory',
        icon: Icons.inventory_2_rounded,
        items: [
          if (access.can('cat.view') || access.can('mt.view'))
            const _NavItem(
              id: 'categories',
              icon: Icons.label_rounded,
              label: 'Categories & Sections',
              screen: CategorySectionMasterScreen(),
              isMaster: true,
            ),
          if (access.can('buf.view'))
            const _NavItem(
              id: 'buffet-master',
              icon: Icons.brunch_dining_rounded,
              label: 'Buffet Master',
              screen: BuffetMasterScreen(),
              isMaster: true,
            ),
          if (gstRegistered && access.can('itm.view'))
            _NavItem(
              id: 'hsn',
              icon: Icons.percent_rounded,
              label: 'HSN / GST',
              screen: HsnMasterScreen(companyId: user.companyId),
              isMaster: true,
            ),
          if (access.can('itm.view'))
            const _NavItem(
              id: 'items',
              icon: Icons.category_rounded,
              label: 'Item Group',
              screen: ItemMasterScreen(),
              isMaster: true,
            ),
          if (access.can('itm.view'))
            const _NavItem(
              id: 'variants',
              icon: Icons.inventory_2_rounded,
              label: 'Item Variant',
              screen: ItemVariantScreen(),
              isMaster: true,
            ),
          if (access.can('stk.view'))
            _NavItem(
              id: 'stock',
              icon: Icons.warehouse_rounded,
              label: 'Stock & Inventory',
              screen: StockSectionScreen(
                openRecipeVariantRequest: _openRecipeVariantRequest,
              ),
              isMaster: true,
            ),
        ],
      ),
      _NavGroup(
        id: 'store-admin',
        name: 'Store & Admin',
        shortLabel: 'Admin',
        subtitle: 'Outlet, Staff & Printers',
        icon: Icons.settings_rounded,
        items: [
          if (access.can('com.view'))
            const _NavItem(
              id: 'company',
              icon: Icons.business_rounded,
              label: 'Company Master',
              screen: CompanyMasterScreen(),
              isMaster: true,
            ),
          if (access.can('tm.view'))
            const _NavItem(
              id: 'table-master',
              icon: Icons.table_restaurant_rounded,
              label: 'Table Master',
              screen: TableMasterScreen(),
              isMaster: true,
            ),
          if (access.can('prn.view'))
            const _NavItem(
              id: 'printing',
              icon: Icons.print_rounded,
              label: 'Printing & Routing',
              screen: PrintingScreen(),
              isMaster: true,
            ),
          if (access.can('usr.view'))
            const _NavItem(
              id: 'users',
              icon: Icons.people_alt_rounded,
              label: 'User Master',
              screen: UserMasterScreen(),
              isMaster: true,
            ),
          if (access.can('hr.view'))
            _NavItem(
              id: 'employees-hr',
              icon: Icons.badge_rounded,
              label: 'Employees & Payroll',
              screen: EmployeeHrHubScreen(user: user),
            ),
          if (access.can('usr.access'))
            _NavItem(
              id: 'roles',
              icon: Icons.admin_panel_settings_rounded,
              label: 'Roles & Access',
              screen: RolesAccessScreen(companyId: user.companyId),
              isMaster: true,
            ),
          if (access.can('set.view'))
            _NavItem(
              id: 'settings',
              icon: Icons.tune_rounded,
              label: 'Settings',
              screen: SettingsScreen(
                openSchemaUpdateRequest: _openSchemaUpdateRequest,
              ),
              isMaster: true,
            ),
          if (AppBootstrap.syncEngineNotifier.value != null)
            const _NavItem(
              id: 'sync',
              icon: Icons.sync_rounded,
              label: 'Sync & Offline',
              screen: SyncScreen(),
              isLocalOnly: true,
            ),
        ],
      ),
    ];

    return allGroups.where((g) => g.items.isNotEmpty).toList();
  }

  /// Renders the app's navigation as either a slide-out [Drawer] (phones —
  /// [isPermanent] false) or a permanently visible side panel next to the
  /// body (desktop/web — [isPermanent] true). Both share one content tree so
  /// the nav never drifts between the two layouts.
  Widget _buildNavPanel(
    BuildContext context,
    bool isDark,
    String selectedId,
    String? activeGroupId,
    List<_NavGroup> groups, {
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
                        ? const Color(0xFF1E1E1E).withValues(alpha: 0.85)
                        : Colors.white.withValues(alpha: 0.88),
                    isDark
                        ? const Color(0xFF121212).withValues(alpha: 0.94)
                        : Colors.white.withValues(alpha: 0.96),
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
                            ? _buildNavRail(
                                isDark,
                                selectedId,
                                activeGroupId,
                                groups,
                              )
                            : _buildNavList(
                                context,
                                isDark,
                                selectedId,
                                activeGroupId,
                                groups,
                                close,
                                showToggle: true,
                              ),
                      ),
                    )
                  : _buildNavList(
                      context,
                      isDark,
                      selectedId,
                      activeGroupId,
                      groups,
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
      child: Drawer(width: isMobile ? 276.0 : 292.0, child: content),
    );
  }

  /// Full nav: compact brand header + 4 single-open accordion modules + sticky footer.
  Widget _buildNavList(
    BuildContext context,
    bool isDark,
    String selectedId,
    String? activeGroupId,
    List<_NavGroup> groups,
    VoidCallback close, {
    bool showToggle = false,
  }) {
    final dividerColor = isDark
        ? Colors.white.withValues(alpha: 0.08)
        : Colors.black.withValues(alpha: 0.06);

    return Column(
      children: [
        _buildDrawerBrandHeader(isDark, showToggle: showToggle),
        Divider(height: 1, thickness: 1, color: dividerColor),
        Expanded(
          child: ListView(
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(10, 12, 10, 12),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 2, 12, 8),
                child: Text(
                  'MODULES (${groups.length})',
                  style: GoogleFonts.inter(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: isDark
                        ? AppColors.textWhiteMuted.withValues(alpha: 0.6)
                        : AppColors.textDarkMuted.withValues(alpha: 0.65),
                    letterSpacing: 1.2,
                  ),
                ),
              ),
              for (final g in groups) ...[
                _buildAccordionGroup(
                  group: g,
                  isOpen: _expandedGroupId == g.id,
                  hasActive: activeGroupId == g.id,
                  selectedId: selectedId,
                  isDark: isDark,
                  close: close,
                ),
                const SizedBox(height: 6),
              ],
            ],
          ),
        ),
        _buildDrawerFooter(
          context,
          isDark,
          selectedId: selectedId,
          close: close,
        ),
      ],
    );
  }

  Widget _buildAccordionGroup({
    required _NavGroup group,
    required bool isOpen,
    required bool hasActive,
    required String selectedId,
    required bool isDark,
    required VoidCallback close,
  }) {
    final accent = isDark ? AppColors.primaryAmber : AppColors.primaryOrange;
    final surfaceSoft = isDark
        ? Colors.white.withValues(alpha: 0.04)
        : Colors.black.withValues(alpha: 0.03);
    final borderColor = isDark
        ? Colors.white.withValues(alpha: 0.08)
        : Colors.black.withValues(alpha: 0.06);
    final highlighted = isOpen || hasActive;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      decoration: BoxDecoration(
        color: isOpen ? surfaceSoft : surfaceSoft.withValues(alpha: 0),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: isOpen ? borderColor : borderColor.withValues(alpha: 0),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: () => _toggleAccordionGroup(group.id),
              borderRadius: BorderRadius.circular(16),
              hoverColor: accent.withValues(alpha: 0.07),
              splashColor: accent.withValues(alpha: 0.1),
              highlightColor: accent.withValues(alpha: 0.08),
              focusColor: accent.withValues(alpha: 0.06),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 10,
                ),
                child: Row(
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(11),
                        color: highlighted
                            ? accent.withValues(alpha: 0.12)
                            : (isDark
                                  ? Colors.white.withValues(alpha: 0.06)
                                  : Colors.white),
                        border: Border.all(
                          color: highlighted
                              ? accent.withValues(alpha: 0.3)
                              : borderColor,
                        ),
                      ),
                      child: Icon(
                        group.icon,
                        size: 19,
                        color: highlighted
                            ? accent
                            : (isDark
                                  ? AppColors.textWhiteMuted
                                  : AppColors.textDarkMuted),
                      ),
                    ),
                    const SizedBox(width: 11),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  group.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.inter(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                    color: isDark
                                        ? Colors.white
                                        : AppColors.textDark,
                                  ),
                                ),
                              ),
                              if (hasActive && !isOpen) ...[
                                const SizedBox(width: 6),
                                Container(
                                  width: 6,
                                  height: 6,
                                  decoration: BoxDecoration(
                                    color: accent,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 1),
                          Text(
                            group.subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.inter(
                              fontSize: 12,
                              color: isDark
                                  ? AppColors.textWhiteMuted
                                  : AppColors.textDarkMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: isDark
                            ? Colors.white.withValues(alpha: 0.06)
                            : Colors.white,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: borderColor),
                      ),
                      child: Text(
                        '${group.items.length}',
                        style: GoogleFonts.inter(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: isDark
                              ? AppColors.textWhiteMuted
                              : AppColors.textDarkMuted,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    AnimatedRotation(
                      turns: isOpen ? 0.5 : 0.0,
                      duration: const Duration(milliseconds: 220),
                      curve: Curves.easeOutCubic,
                      child: Icon(
                        Icons.keyboard_arrow_down_rounded,
                        size: 18,
                        color: isOpen
                            ? accent
                            : (isDark
                                  ? AppColors.textWhiteMuted
                                  : AppColors.textDarkMuted),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          ClipRect(
            child: AnimatedSize(
              duration: const Duration(milliseconds: 240),
              curve: Curves.easeOutCubic,
              alignment: Alignment.topCenter,
              child: isOpen
                  ? Padding(
                      padding: const EdgeInsets.fromLTRB(6, 0, 6, 8),
                      child: Column(
                        children: [
                          for (final item in group.items)
                            _buildSubItem(
                              item: item,
                              isSelected: selectedId == item.id,
                              isDark: isDark,
                              onTap: () => _selectNavItem(
                                item.id,
                                groupId: group.id,
                                closeDrawer: close,
                              ),
                            ),
                        ],
                      ),
                    )
                  : const SizedBox(width: double.infinity, height: 0),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSubItem({
    required _NavItem item,
    required bool isSelected,
    required bool isDark,
    required VoidCallback onTap,
  }) {
    final activeColor = isDark
        ? AppColors.primaryAmber
        : AppColors.primaryOrange;
    final selectedBg = isDark
        ? Colors.white.withValues(alpha: 0.08)
        : Colors.white;
    final iconColor = isSelected
        ? activeColor
        : (isDark ? AppColors.textWhiteMuted : AppColors.textDarkMuted);

    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          // Fade to transparent white/tint rather than transparent black so
          // deselected tiles don't interpolate through grey mid-transition.
          color: isSelected ? selectedBg : selectedBg.withValues(alpha: 0),
          boxShadow: isSelected && !isDark
              ? [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.05),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ]
              : null,
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(12),
            hoverColor: activeColor.withValues(alpha: 0.06),
            splashColor: activeColor.withValues(alpha: 0.1),
            highlightColor: activeColor.withValues(alpha: 0.08),
            focusColor: activeColor.withValues(alpha: 0.06),
            child: Stack(
              children: [
                if (isSelected)
                  Positioned(
                    left: 0,
                    top: 8,
                    bottom: 8,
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
                    horizontal: 13,
                    vertical: 9,
                  ),
                  child: Row(
                    children: [
                      Icon(item.icon, size: 18, color: iconColor),
                      const SizedBox(width: 11),
                      Expanded(
                        child: Text(
                          item.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.inter(
                            fontSize: 14,
                            fontWeight: isSelected
                                ? FontWeight.w600
                                : FontWeight.w500,
                            color: isSelected
                                ? activeColor
                                : (isDark
                                      ? AppColors.textWhiteMuted
                                      : AppColors.textDarkMuted),
                          ),
                        ),
                      ),
                      if (item.isLocalOnly)
                        _SyncNavItemBadge(isSelected: isSelected),
                      if (_guideBadge(item.id) case final badge?)
                        _GuideNavBadge(label: badge.$1, done: badge.$2),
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

  /// Setup progress next to a menu entry while the guide is showing.
  (String, bool)? _guideBadge(String id) {
    final g = _guide;
    if (g == null) return null;
    String status(bool done, String todo) => done ? 'Done' : todo;
    return switch (id) {
      'pos' => ('${g.itemCount} items', g.itemsDone),
      'tables' => ('${g.tableCount} tables', g.tablesDone),
      'company' => (status(g.companyDone, 'Basic'), g.companyDone),
      'items' => (
        g.itemsDone ? '${g.itemCount} added' : 'Required',
        g.itemsDone,
      ),
      'table-master' => (status(g.tablesDone, 'Optional'), g.tablesDone),
      'users' || 'printing' => (status(g.teamDone, 'Optional'), g.teamDone),
      _ => null,
    };
  }

  /// Collapsed nav ("diexpand"): 4 module icons with hover/tap flyout popovers,
  /// plus pinned profile avatar and logout button at the bottom.
  Widget _buildNavRail(
    bool isDark,
    String selectedId,
    String? activeGroupId,
    List<_NavGroup> groups,
  ) {
    final dividerColor = isDark
        ? Colors.white.withValues(alpha: 0.08)
        : Colors.black.withValues(alpha: 0.06);
    final accent = isDark ? AppColors.primaryAmber : AppColors.primaryOrange;

    return Column(
      children: [
        Padding(
          padding: EdgeInsets.only(
            top: MediaQuery.of(context).padding.top + 16,
            bottom: 14,
          ),
          child: Column(
            children: [
              _buildLogoMark(),
              const SizedBox(height: 12),
              _buildNavToggle(isDark),
            ],
          ),
        ),
        Divider(height: 1, thickness: 1, color: dividerColor),
        Expanded(
          child: ListView(
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.symmetric(vertical: 12),
            children: [
              for (final g in groups)
                _RailModuleButton(
                  group: g,
                  hasActive: activeGroupId == g.id,
                  isFlyoutOpen: _openFlyoutGroupId == g.id,
                  selectedId: selectedId,
                  isDark: isDark,
                  railWidth: _navCollapsedWidth,
                  showSyncBadge: g.id == 'store-admin',
                  onHoverEnter: () => _openFlyout(g.id),
                  onHoverExit: _scheduleCloseFlyout,
                  onTap: () => _toggleFlyoutTap(g.id),
                  onSelectItem: (itemId) =>
                      _selectNavItem(itemId, groupId: g.id),
                  onDismiss: _dismissFlyout,
                ),
            ],
          ),
        ),
        Container(
          padding: EdgeInsets.fromLTRB(
            8,
            10,
            8,
            MediaQuery.of(context).padding.bottom + 12,
          ),
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: dividerColor)),
          ),
          child: Column(
            children: [
              _RailLocalDeviceChip(
                isDark: isDark,
                isSelected: selectedId == 'sync',
                onTap: () => _selectNavItem('sync', groupId: 'store-admin'),
              ),
              Tooltip(
                message: '${widget.user.fullName} • My Profile',
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    onTap: () => _selectNavItem('profile'),
                    customBorder: const CircleBorder(),
                    child: Container(
                      padding: const EdgeInsets.all(2),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: selectedId == 'profile'
                              ? accent
                              : Colors.transparent,
                          width: 2,
                        ),
                      ),
                      child: _buildUserAvatar(38),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              _buildLogoutIconButton(isDark),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildDrawerBrandHeader(bool isDark, {bool showToggle = false}) {
    return Padding(
      padding: EdgeInsets.only(
        top: MediaQuery.of(context).padding.top + 16,
        left: 18,
        right: 16,
        bottom: 14,
      ),
      child: Row(
        children: [
          _buildLogoMark(),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Rasabhojan',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.spaceGrotesk(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    color: isDark ? Colors.white : AppColors.textDark,
                    letterSpacing: -0.35,
                    height: 1.1,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '4-Module Workspace',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: isDark
                        ? AppColors.textWhiteMuted
                        : AppColors.textDarkMuted,
                  ),
                ),
              ],
            ),
          ),
          if (showToggle) ...[
            const SizedBox(width: 8),
            _buildNavToggle(isDark),
          ],
        ],
      ),
    );
  }

  Widget _buildDrawerFooter(
    BuildContext context,
    bool isDark, {
    required String selectedId,
    required VoidCallback close,
  }) {
    final user = widget.user;
    final accent = isDark ? AppColors.primaryAmber : AppColors.primaryOrange;
    final roleLabel = ref
        .watch(currentAccessProvider)
        .roleLabel(user.role)
        .toUpperCase();
    final isProfileActive = selectedId == 'profile';
    final dividerColor = isDark
        ? Colors.white.withValues(alpha: 0.08)
        : Colors.black.withValues(alpha: 0.06);
    final pillBg = isProfileActive
        ? accent.withValues(alpha: 0.12)
        : (isDark
              ? Colors.white.withValues(alpha: 0.05)
              : Colors.black.withValues(alpha: 0.035));

    return Container(
      padding: EdgeInsets.fromLTRB(
        12,
        10,
        12,
        MediaQuery.of(context).padding.bottom + 12,
      ),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: dividerColor)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _DrawerLocalDeviceBar(
            isDark: isDark,
            isSelected: selectedId == 'sync',
            onTap: () => _selectNavItem(
              'sync',
              groupId: 'store-admin',
              closeDrawer: close,
            ),
          ),
          Row(
            children: [
          Expanded(
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: () => _selectNavItem('profile', closeDrawer: close),
                borderRadius: BorderRadius.circular(14),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: pillBg,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: isProfileActive
                          ? accent.withValues(alpha: 0.35)
                          : Colors.transparent,
                    ),
                  ),
                  child: Row(
                    children: [
                      _buildUserAvatar(36),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              user.fullName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.inter(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                                color: isDark
                                    ? Colors.white
                                    : AppColors.textDark,
                              ),
                            ),
                            const SizedBox(height: 1),
                            Text(
                              user.lastLogin != null
                                  ? '$roleLabel • ${_formatDateTime(user.lastLogin!)}'
                                  : roleLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.inter(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: accent,
                                letterSpacing: 0.3,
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
          ),
          const SizedBox(width: 8),
          _buildLogoutIconButton(isDark),
        ],
      ),
        ],
      ),
    );
  }

  Widget _buildLogoutIconButton(bool isDark) {
    return Tooltip(
      message: 'Logout',
      child: Material(
        color: AppColors.error.withValues(alpha: isDark ? 0.18 : 0.10),
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          onTap: _signingOut
              ? null
              : () async {
                  setState(() => _signingOut = true);
                  try {
                    await ref.read(authStateProvider.notifier).signOut();
                  } catch (e) {
                    if (mounted) AppFeedback.error(context, e);
                  } finally {
                    if (mounted) setState(() => _signingOut = false);
                  }
                },
          borderRadius: BorderRadius.circular(12),
          hoverColor: AppColors.error.withValues(alpha: 0.16),
          child: SizedBox(
            width: 38,
            height: 38,
            child: _signingOut
                ? const Center(
                    child: SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: AppColors.error,
                      ),
                    ),
                  )
                : const Icon(
                    Icons.logout_rounded,
                    size: 18,
                    color: AppColors.error,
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
          fontSize: 14,
          fontWeight: FontWeight.w700,
          color: Colors.white,
        ),
      ),
    ),
  );
}

class _RailModuleButton extends StatefulWidget {
  const _RailModuleButton({
    required this.group,
    required this.hasActive,
    required this.isFlyoutOpen,
    required this.selectedId,
    required this.isDark,
    required this.railWidth,
    required this.onHoverEnter,
    required this.onHoverExit,
    required this.onTap,
    required this.onSelectItem,
    required this.onDismiss,
    this.showSyncBadge = false,
  });

  final _NavGroup group;
  final bool hasActive;
  final bool isFlyoutOpen;
  final String selectedId;
  final bool isDark;
  final double railWidth;
  final VoidCallback onHoverEnter;
  final VoidCallback onHoverExit;
  final VoidCallback onTap;
  final ValueChanged<String> onSelectItem;
  final VoidCallback onDismiss;
  final bool showSyncBadge;

  @override
  State<_RailModuleButton> createState() => _RailModuleButtonState();
}

class _RailModuleButtonState extends State<_RailModuleButton> {
  final LayerLink _layerLink = LayerLink();
  final OverlayPortalController _overlayController = OverlayPortalController();

  @override
  void initState() {
    super.initState();
    if (widget.isFlyoutOpen) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.isFlyoutOpen) {
          _overlayController.show();
        }
      });
    }
  }

  @override
  void didUpdateWidget(covariant _RailModuleButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isFlyoutOpen != oldWidget.isFlyoutOpen) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (widget.isFlyoutOpen && !_overlayController.isShowing) {
          _overlayController.show();
        } else if (!widget.isFlyoutOpen && _overlayController.isShowing) {
          _overlayController.hide();
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final activeColor = widget.isDark
        ? AppColors.primaryAmber
        : AppColors.primaryOrange;
    final highlighted = widget.hasActive || widget.isFlyoutOpen;
    final fg = highlighted
        ? activeColor
        : (widget.isDark
              ? AppColors.textWhiteMuted
              : AppColors.textDarkMuted);

    return OverlayPortal(
      controller: _overlayController,
      overlayChildBuilder: _buildFlyoutOverlay,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: MouseRegion(
          onEnter: (_) => widget.onHoverEnter(),
          onExit: (_) => widget.onHoverExit(),
          child: CompositedTransformTarget(
            link: _layerLink,
            child: Stack(
              alignment: Alignment.center,
              children: [
                if (widget.hasActive)
                  Positioned(
                    left: 0,
                    top: 12,
                    bottom: 12,
                    child: Container(
                      width: 3.5,
                      decoration: BoxDecoration(
                        color: activeColor,
                        borderRadius: const BorderRadius.horizontal(
                          right: Radius.circular(4),
                        ),
                      ),
                    ),
                  ),
                Center(
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      onTap: widget.onTap,
                      borderRadius: BorderRadius.circular(15),
                      hoverColor: activeColor.withValues(alpha: 0.08),
                      splashColor: activeColor.withValues(alpha: 0.14),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        width: 54,
                        height: 50,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(15),
                          color: highlighted
                              ? activeColor.withValues(alpha: 0.12)
                              : Colors.transparent,
                          border: Border.all(
                            color: widget.isFlyoutOpen
                                ? activeColor.withValues(alpha: 0.35)
                                : Colors.transparent,
                          ),
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(widget.group.icon, size: 20, color: fg),
                            const SizedBox(height: 3),
                            Text(
                              widget.group.shortLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.inter(
                                fontSize: 9,
                                fontWeight: FontWeight.w700,
                                color: fg,
                                height: 1,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                if (widget.showSyncBadge)
                  Positioned(
                    top: 3,
                    right: 7,
                    child: _LocalSyncListener(
                      builder: (context, engine, snap) {
                        final badgeText = snap.failedCount > 0
                            ? (snap.failedCount > 99
                                ? '99+'
                                : '${snap.failedCount}')
                            : (snap.isOffline || snap.schemaMismatch
                                ? '!'
                                : (snap.waitingCount > 0
                                    ? '${snap.waitingCount}'
                                    : null));
                        if (badgeText == null) return const SizedBox.shrink();
                        final badgeColor =
                            (snap.failedCount > 0 ||
                                snap.isOffline ||
                                snap.schemaMismatch)
                            ? AppColors.error
                            : AppColors.warning;
                        return IgnorePointer(
                          child: Container(
                            constraints: const BoxConstraints(
                              minWidth: 16,
                              minHeight: 16,
                            ),
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            decoration: BoxDecoration(
                              color: badgeColor,
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: widget.isDark
                                    ? const Color(0xFF181818)
                                    : Colors.white,
                                width: 1.5,
                              ),
                            ),
                            alignment: Alignment.center,
                            child: Text(
                              badgeText,
                              style: GoogleFonts.inter(
                                fontSize: 9,
                                fontWeight: FontWeight.w800,
                                color: Colors.white,
                                height: 1,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildFlyoutOverlay(BuildContext context) {
    if (!widget.isFlyoutOpen) return const SizedBox.shrink();

    final screenH = MediaQuery.sizeOf(context).height;
    final box = this.context.findRenderObject() as RenderBox?;
    final dy = box?.localToGlobal(Offset.zero).dy ?? 0;
    final openUpward = dy > screenH * 0.55;

    final accent = widget.isDark
        ? AppColors.primaryAmber
        : AppColors.primaryOrange;
    final cardBg = widget.isDark ? const Color(0xFF1C1C26) : Colors.white;
    final borderColor = widget.isDark
        ? Colors.white.withValues(alpha: 0.10)
        : Colors.black.withValues(alpha: 0.08);
    final selectedBg = widget.isDark
        ? Colors.white.withValues(alpha: 0.08)
        : accent.withValues(alpha: 0.08);

    return Stack(
      children: [
        // Dismiss when tapping anywhere outside the rail.
        Positioned(
          left: widget.railWidth,
          top: 0,
          right: 0,
          bottom: 0,
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: widget.onDismiss,
          ),
        ),
        CompositedTransformFollower(
          link: _layerLink,
          showWhenUnlinked: false,
          targetAnchor: openUpward ? Alignment.bottomRight : Alignment.topRight,
          followerAnchor: openUpward
              ? Alignment.bottomLeft
              : Alignment.topLeft,
          offset: Offset(0, openUpward ? 4 : -4),
          child: MouseRegion(
            onEnter: (_) => widget.onHoverEnter(),
            onExit: (_) => widget.onHoverExit(),
            // Left padding acts as an invisible hover bridge across the gap.
            child: Padding(
              padding: const EdgeInsets.only(left: 12),
              child: Material(
                color: Colors.transparent,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minWidth: 248,
                    maxWidth: 248,
                    maxHeight: screenH - 32,
                  ),
                  child: Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: cardBg,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: borderColor),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(
                            alpha: widget.isDark ? 0.55 : 0.18,
                          ),
                          blurRadius: 34,
                          offset: const Offset(0, 12),
                        ),
                      ],
                    ),
                    child: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(8, 6, 8, 10),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        widget.group.name,
                                        style: GoogleFonts.spaceGrotesk(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w700,
                                          color: widget.isDark
                                              ? Colors.white
                                              : AppColors.textDark,
                                        ),
                                      ),
                                      const SizedBox(height: 1),
                                      Text(
                                        widget.group.subtitle,
                                        style: GoogleFonts.inter(
                                          fontSize: 12,
                                          color: widget.isDark
                                              ? AppColors.textWhiteMuted
                                              : AppColors.textDarkMuted,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: accent.withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Text(
                                    '${widget.group.items.length}',
                                    style: GoogleFonts.inter(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: accent,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Divider(height: 1, thickness: 1, color: borderColor),
                          const SizedBox(height: 6),
                          for (final item in widget.group.items)
                            Padding(
                              padding: const EdgeInsets.only(top: 2),
                              child: InkWell(
                                onTap: () => widget.onSelectItem(item.id),
                                borderRadius: BorderRadius.circular(12),
                                hoverColor: accent.withValues(alpha: 0.06),
                                splashColor: accent.withValues(alpha: 0.1),
                                highlightColor: accent.withValues(alpha: 0.08),
                                focusColor: accent.withValues(alpha: 0.06),
                                child: Container(
                                  decoration: BoxDecoration(
                                    color: widget.selectedId == item.id
                                        ? selectedBg
                                        : selectedBg.withValues(alpha: 0),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Stack(
                                    children: [
                                      if (widget.selectedId == item.id)
                                        Positioned(
                                          left: 0,
                                          top: 8,
                                          bottom: 8,
                                          child: Container(
                                            width: 3,
                                            decoration: BoxDecoration(
                                              color: accent,
                                              borderRadius:
                                                  const BorderRadius.horizontal(
                                                    right: Radius.circular(4),
                                                  ),
                                            ),
                                          ),
                                        ),
                                      Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 12,
                                          vertical: 9,
                                        ),
                                        child: Row(
                                          children: [
                                            Icon(
                                              item.icon,
                                              size: 17,
                                              color: widget.selectedId == item.id
                                                  ? accent
                                                  : (widget.isDark
                                                        ? AppColors
                                                              .textWhiteMuted
                                                        : AppColors
                                                              .textDarkMuted),
                                            ),
                                            const SizedBox(width: 10),
                                            Expanded(
                                              child: Text(
                                                item.label,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: GoogleFonts.inter(
                                                  fontSize: 14,
                                                  fontWeight:
                                                      widget.selectedId ==
                                                          item.id
                                                      ? FontWeight.w600
                                                      : FontWeight.w500,
                                                  color:
                                                      widget.selectedId ==
                                                          item.id
                                                      ? accent
                                                      : (widget.isDark
                                                            ? AppColors
                                                                  .textWhiteMuted
                                                            : AppColors
                                                                  .textDarkMuted),
                                                ),
                                              ),
                                            ),
                                            if (item.isLocalOnly)
                                              Container(
                                                margin: const EdgeInsets.only(
                                                  left: 6,
                                                ),
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 5,
                                                      vertical: 2,
                                                    ),
                                                decoration: BoxDecoration(
                                                  color: AppColors.info
                                                      .withValues(alpha: 0.12),
                                                  borderRadius:
                                                      BorderRadius.circular(5),
                                                ),
                                                child: Text(
                                                  'LOCAL',
                                                  style: GoogleFonts.inter(
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.w700,
                                                    color: AppColors.info,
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
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _NavGroup {
  final String id;
  final String name;
  final String shortLabel;
  final String subtitle;
  final IconData icon;
  final List<_NavItem> items;

  const _NavGroup({
    required this.id,
    required this.name,
    required this.shortLabel,
    required this.subtitle,
    required this.icon,
    required this.items,
  });
}

class _NavItem {
  final String id;
  final IconData icon;
  final String label;
  final Widget screen;
  final bool isMaster;
  final bool isLocalOnly;

  const _NavItem({
    required this.id,
    required this.icon,
    required this.label,
    required this.screen,
    this.isMaster = false,
    this.isLocalOnly = false,
  });
}

class _LocalSyncListener extends StatelessWidget {
  const _LocalSyncListener({required this.builder});

  final Widget Function(
    BuildContext context,
    SyncEngine engine,
    SyncSnapshot snap,
  )
  builder;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<SyncEngine?>(
      valueListenable: AppBootstrap.syncEngineNotifier,
      builder: (context, engine, _) {
        if (engine == null) return const SizedBox.shrink();
        return ValueListenableBuilder<SyncSnapshot>(
          valueListenable: engine.status,
          builder: (context, snap, _) => builder(context, engine, snap),
        );
      },
    );
  }
}

class _SyncNavItemBadge extends StatelessWidget {
  const _SyncNavItemBadge({required this.isSelected});

  final bool isSelected;

  @override
  Widget build(BuildContext context) {
    return _LocalSyncListener(
      builder: (context, engine, snap) {
        final hasAlert =
            snap.failedCount > 0 ||
            snap.waitingCount > 0 ||
            snap.isOffline ||
            snap.schemaMismatch;
        final v = syncStatusVisual(snap);
        final bg = hasAlert
            ? v.bg
            : AppColors.info.withValues(alpha: isSelected ? 0.18 : 0.12);
        final fg = hasAlert ? v.fg : AppColors.info;
        final text = hasAlert ? v.label : 'LOCAL';
        return Container(
          margin: const EdgeInsets.only(left: 6),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(5),
          ),
            child: Text(
            text,
            style: GoogleFonts.inter(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: fg,
            ),
          ),
        );
      },
    );
  }
}

class _RailLocalDeviceChip extends StatelessWidget {
  const _RailLocalDeviceChip({
    required this.isDark,
    required this.isSelected,
    required this.onTap,
  });

  final bool isDark;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final accent = isDark ? AppColors.primaryAmber : AppColors.primaryOrange;
    return _LocalSyncListener(
      builder: (context, engine, snap) {
        final v = syncStatusVisual(snap);
        final code = engine.store.effectiveDeviceCode;
        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Tooltip(
            message: 'Local · $code (${v.label}) — Open Sync & Offline',
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: onTap,
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  width: 56,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: isSelected
                        ? accent.withValues(alpha: 0.12)
                        : (isDark
                              ? Colors.white.withValues(alpha: 0.05)
                              : Colors.black.withValues(alpha: 0.035)),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: isSelected
                          ? accent.withValues(alpha: 0.45)
                          : (isDark
                                ? Colors.white.withValues(alpha: 0.09)
                                : Colors.black.withValues(alpha: 0.08)),
                    ),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Container(
                            width: 7,
                            height: 7,
                            decoration: BoxDecoration(
                              color: v.dot,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              code,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.jetBrainsMono(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: isDark
                                    ? Colors.white
                                    : AppColors.textDark,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 1),
                      Text(
                        'LOCAL',
                        style: GoogleFonts.inter(
                          fontSize: 9.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.4,
                          color: isDark
                              ? AppColors.textWhiteMuted
                              : AppColors.textDarkMuted,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _DrawerLocalDeviceBar extends StatelessWidget {
  const _DrawerLocalDeviceBar({
    required this.isDark,
    required this.isSelected,
    required this.onTap,
  });

  final bool isDark;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final accent = isDark ? AppColors.primaryAmber : AppColors.primaryOrange;
    return _LocalSyncListener(
      builder: (context, engine, snap) {
        final v = syncStatusVisual(snap);
        final code = engine.store.effectiveDeviceCode;
        return Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(11),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: isSelected
                      ? accent.withValues(alpha: 0.12)
                      : (isDark
                            ? Colors.white.withValues(alpha: 0.04)
                            : Colors.black.withValues(alpha: 0.03)),
                  borderRadius: BorderRadius.circular(11),
                  border: Border.all(
                    color: isSelected
                        ? accent.withValues(alpha: 0.35)
                        : (isDark
                              ? Colors.white.withValues(alpha: 0.08)
                              : Colors.black.withValues(alpha: 0.06)),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.storage_rounded,
                      size: 14,
                      color: isDark
                          ? AppColors.textWhiteMuted
                          : AppColors.textDarkMuted,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'Local · $code',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.jetBrainsMono(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: isDark ? Colors.white : AppColors.textDark,
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: v.bg,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 6,
                            height: 6,
                            decoration: BoxDecoration(
                              color: v.dot,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 5),
                          Text(
                            v.label,
                            style: GoogleFonts.inter(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: v.fg,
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
      },
    );
  }
}

class _GuideNavBadge extends StatelessWidget {
  const _GuideNavBadge({required this.label, required this.done});

  final String label;
  final bool done;

  @override
  Widget build(BuildContext context) {
    final color = done ? GuideStyle.success : GuideStyle.warning;
    return Container(
      margin: const EdgeInsets.only(left: 6),
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: GoogleFonts.inter(
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
}
