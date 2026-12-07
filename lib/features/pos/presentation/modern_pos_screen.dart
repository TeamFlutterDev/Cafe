import 'dart:io';
import 'package:cafe/core/widgets/saved_dialog.dart';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/backend/backend.dart';
import '../../../core/utils/api_helper.dart';
import '../../../core/widgets/pos_widgets.dart';
import '../../../core/widgets/window_class.dart';
import '../../../models/models.dart';
import '../widgets/menu_timing_chip.dart';
import '../../../providers/providers.dart';
import 'package:speech_to_text/speech_to_text.dart';
import '../../../core/services/local_parser_service.dart';
import '../../../core/access/access_guard.dart';

/// Modern POS Screen — Tablet-first split layout
/// Left: Item categories + grid | Right: sticky billing panel
class ModernPosScreen extends ConsumerStatefulWidget {
  const ModernPosScreen({super.key});

  @override
  ConsumerState<ModernPosScreen> createState() => _ModernPosScreenState();
}

class _ModernPosScreenState extends ConsumerState<ModernPosScreen>
    with TickerProviderStateMixin {
  /// Set after a manager approves a discount; cleared with the bill.
  bool _discountApproved = false;

  bool get _mayDiscount =>
      _discountApproved ||
      ref.read(currentAccessProvider).allows('pos.discount');

  String _searchQuery = '';
  final _searchController = TextEditingController();
  // Owned focus node for the search field so the cursor only appears when the
  // field is explicitly tapped — tapping elsewhere / scrolling drops focus.
  final FocusNode _searchFocusNode = FocusNode();
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();

  // Cart Animation State
  String? _lastAddedItemName;
  bool _showCartAnimation = false;
  bool _isCartExpanded = false;

  // Desktop bill panel: user can manually collapse it. Reset when the cart
  // empties so the next added item brings the panel back automatically.
  bool _cartPanelCollapsed = false;
  // Whether the menu currently reserves room for the panel. Set the moment the
  // panel opens; cleared only after its slide-out finishes, so the menu grid
  // reflows once per open/close instead of every animation frame.
  bool _cartPanelReserved = false;
  static const double _cartPanelWidth = 380;
  static const Duration _cartPanelDuration = Duration(milliseconds: 320);
  DateTime? _lastAddEvent;

  // Top bar filter panel
  bool _showFilters = false;

  // When true the app bar is collapsed away (search pinned in its place). Flips
  // only after the grid is scrolled past a threshold — not 1:1 with scrolling.
  bool _appBarCollapsed = false;

  // Group view toggle. ON: show Item Group chips + the selected group's items.
  // OFF: hide the group chips and show every selling item (variant) in one grid.
  bool _groupView = true;

  // Tiles that have already played their entrance animation. GridView recycles
  // tiles as you scroll, so without this each tile re-animates every time it
  // re-enters the viewport (e.g. scrolling back up). We animate a tile only on
  // its first appearance and show it statically thereafter.
  final Set<String> _animatedTiles = {};

  // Billing state — guards against double-tap and drives button spinner.
  // A ValueNotifier (not setState) so the panel updates even when it lives in
  // the modal bottom sheet, which is a separate route from this screen.
  final ValueNotifier<String?> _processingPayment = ValueNotifier<String?>(
    null,
  );

  // Voice AI State
  final SpeechToText _speechToText = SpeechToText();
  bool _isListening = false;
  bool _isProcessingAI = false;
  bool _isVoiceAIEnabled = false;
  String _lastWords = '';
  final _localParser = LocalParserService();

  @override
  void initState() {
    super.initState();
    _initSpeech();
  }

  void _initSpeech() async {
    await _speechToText.initialize();
    if (mounted) setState(() {});
  }

  void _startListening() async {
    await _speechToText.listen(onResult: _onSpeechResult);
    setState(() => _isListening = true);
  }

  void _stopListening() async {
    await _speechToText.stop();
    setState(() {
      _isListening = false;
      if (_lastWords.isNotEmpty && _isVoiceAIEnabled) {
        _processVoiceOrder(_lastWords);
      }
    });
  }

  void _onSpeechResult(result) {
    debugPrint('Speech result: ${result.recognizedWords}');
    setState(() {
      _lastWords = result.recognizedWords;
    });
  }

  Future<void> _processVoiceOrder(String text) async {
    if (text.isEmpty) return;
    setState(() => _isProcessingAI = true);

    try {
      final user = ref.read(authStateProvider).value;
      if (user == null) return;

      final itemsAsync = ref.read(allItemsProvider(user.companyId));
      final items = itemsAsync.value ?? [];

      final orders = _localParser.parseOrder(text, items);

      if (orders.isNotEmpty) {
        _applyVoiceOrderToCart(orders, items);
      }
    } finally {
      if (mounted) setState(() => _isProcessingAI = false);
    }
  }

  void _applyVoiceOrderToCart(List<dynamic> orders, List<Item> items) {
    try {
      for (final order in orders) {
        final itemName = (order['item'] as String).toLowerCase().trim();
        final qty = (order['qty'] as num).toInt();

        Item? matchedItem;
        ItemVariant? matchedVariant;

        for (final item in items) {
          if (item.itemName.toLowerCase().trim() == itemName) {
            matchedItem = item;
            break;
          }
          if (item.hasVariants) {
            for (final v in item.variants) {
              if (v.variantName.toLowerCase().trim() == itemName ||
                  "${item.itemName} ${v.variantName}".toLowerCase().trim() ==
                      itemName) {
                matchedItem = item;
                matchedVariant = v;
                break;
              }
            }
          }
          if (matchedItem != null) break;
        }

        if (matchedItem == null) {
          for (final item in items) {
            if (item.itemName.toLowerCase().contains(itemName) ||
                itemName.contains(item.itemName.toLowerCase())) {
              matchedItem = item;
              break;
            }
          }
        }

        if (matchedItem != null) {
          for (int i = 0; i < qty; i++) {
            _triggerCartAnimation(matchedItem, matchedVariant);
          }
        }
      }

      AppFeedback.success(context, 'AI added ${orders.length} items to order');
    } catch (e) {
      debugPrint('Cart parse error: $e');
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    _searchFocusNode.dispose();
    _processingPayment.dispose();
    super.dispose();
  }

  /// Drops focus from the search field around a drawer opening/closing. On
  /// close we unfocus again after the frame because Flutter restores focus to
  /// the node that was focused when the drawer opened (the search field),
  /// which otherwise brings the cursor/keyboard back.
  void _dismissSearchFocusOnDrawer(bool isOpen) {
    FocusScope.of(context).unfocus();
    if (!isOpen) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) FocusManager.instance.primaryFocus?.unfocus();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final size = MediaQuery.of(context).size;
    final isTablet = size.width > 800;
    final cart = ref.watch(cartProvider(null));
    final cartNotifier = ref.read(cartProvider(null).notifier);
    final authState = ref.watch(authStateProvider);
    final user = authState.value;

    if (user == null) return const SizedBox.shrink();

    ref.listen<List<CartItem>>(cartProvider(null), (prev, next) {
      if (next.isEmpty && _cartPanelCollapsed) {
        setState(() => _cartPanelCollapsed = false);
      }
    });

    final itemGroupsAsync = ref.watch(itemGroupsProvider(user.companyId));
    // Company-level toggle: when off, the menu renders compact image-free tiles.
    final showImages =
        ref.watch(companyProvider(user.companyId)).value?.showItemImages ??
        true;

    // `MediaQuery`'s width is the whole browser window, not the space this
    // screen actually gets once the permanent web nav panel (home_shell.dart)
    // takes its 300px — `LayoutBuilder` measures what's really available here,
    // so the desktop cart panel only appears when there's genuinely room for
    // menu + cart side-by-side, on any platform/window shape.
    return LayoutBuilder(
      builder: (context, constraints) {
        final desktopCart = constraints.maxWidth >= 1000;
        return Scaffold(
          key: _scaffoldKey,
          // Keep the search field's cursor/keyboard from lingering around the side
          // menus. Unfocus when a drawer opens; and again after it closes via a
          // post-frame callback, since Flutter otherwise restores focus to the
          // search field (the node that was focused when the drawer opened).
          onDrawerChanged: _dismissSearchFocusOnDrawer,
          onEndDrawerChanged: _dismissSearchFocusOnDrawer,
          drawer: _buildLeftMenu(isDark, user),
          // A permanent side panel replaces the swipe-out cart drawer once there's
          // real desktop width — nothing left for it to toggle.
          endDrawer: desktopCart
              ? null
              : Padding(
                  padding: const EdgeInsets.fromLTRB(0, 16, 16, 16),
                  child: Drawer(
                    width: isTablet ? 340 : size.width * 0.80,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(24),
                    ),
                    child: _buildBillingPanel(cart, cartNotifier, isDark, user),
                  ),
                ),
          body: _buildBody(
            desktopCart: desktopCart,
            menu: _buildMenuArea(
              isDark,
              showImages,
              user,
              itemGroupsAsync,
              cart,
              isTablet,
            ),
            cart: cart,
            cartNotifier: cartNotifier,
            isDark: isDark,
            user: user,
          ),
          // Bottom sheet billing for mobile — the desktop panel above already
          // covers the desktopCart case, so this only ever applies on phones.
          bottomSheet: !isTablet && !desktopCart && cart.isNotEmpty
              ? _buildMobileOrderPanel(cart, user)
              : null,
        );
      },
    );
  }

  Widget _buildMenuArea(
    bool isDark,
    bool showImages,
    UserProfile user,
    AsyncValue<List<Item>> itemGroupsAsync,
    List<CartItem> cart,
    bool isTablet,
  ) {
    return GestureDetector(
      // Tapping anywhere outside the search field drops its focus, so the
      // cursor only shows while the field itself is tapped. Translucent so
      // taps still reach the grid tiles / buttons underneath.
      behavior: HitTestBehavior.translucent,
      onTap: () => FocusScope.of(context).unfocus(),
      child: Stack(
        children: [
          itemGroupsAsync.when(
            data: (items) {
              final allGroups = _activeGroups(items);
              // Menu timings: while not searching, list only the running
              // timing's groups plus all-day groups. Search shows everything.
              final timing = watchMenuTiming(ref, user.companyId);
              final groups = (timing.isConfigured && _searchQuery.isEmpty)
                  ? allGroups.where((g) => timing.showsInGrid(g.id)).toList()
                  : allGroups;
              if (groups.isEmpty) {
                return _fixedTopBar(isDark, user, _buildEmptyState(isDark));
              }
              final selected = _effectiveGroup(groups);
              return _buildScrollableMenu(
                groups,
                selected,
                cart,
                isDark,
                showImages,
                user,
                timing,
              );
            },
            loading: () =>
                _fixedTopBar(isDark, user, _buildSkeletonGrid(isDark)),
            error: (e, _) => _fixedTopBar(
              isDark,
              user,
              _buildNetworkErrorState(e, isDark, user),
            ),
          ),
          // Floating Microphone Button
          if (_isVoiceAIEnabled)
            Positioned(
              right: 20,
              bottom: 20,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_isProcessingAI)
                    const Padding(
                      padding: EdgeInsets.only(bottom: 12),
                      child: CircularProgressIndicator(
                        color: AppColors.primaryAmber,
                      ),
                    )
                  else if (_isListening)
                    Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          margin: const EdgeInsets.only(bottom: 12),
                          decoration: BoxDecoration(
                            color: AppColors.error.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            'Listening...',
                            style: GoogleFonts.inter(
                              color: AppColors.error,
                              fontSize: 8,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        )
                        .animate(onPlay: (controller) => controller.repeat())
                        .fadeOut(duration: 800.ms)
                        .fadeIn(duration: 800.ms),
                  FloatingActionButton(
                        onPressed: _isListening
                            ? _stopListening
                            : _startListening,
                        backgroundColor: _isListening
                            ? AppColors.error
                            : AppColors.primaryOrange,
                        elevation: 8,
                        child: Icon(_isListening ? Icons.stop : Icons.mic),
                      )
                      .animate(target: _isListening ? 1 : 0)
                      .scale(
                        begin: const Offset(1, 1),
                        end: const Offset(1.1, 1.1),
                        duration: 500.ms,
                      ),
                ],
              ),
            ),
          // Toggle arrows (Navigation ONLY)
          _buildSideToggles(isTablet),

          // Swiggy Cart Animation Overlay
          if (_showCartAnimation) _buildCartAnimationOverlay(cart, user),

          // Filter Panel Overlay
          if (_showFilters)
            Positioned(top: 90, right: 20, child: _buildFilterPanel(isDark)),
        ],
      ),
    );
  }

  // ─── FIXED TOP BAR (loading / error / empty states) ────
  /// Non-scrolling layout: app bar stays put above a state widget. Used when
  /// there's nothing to scroll, so the collapsing-bar behavior isn't needed.
  Widget _fixedTopBar(bool isDark, UserProfile user, Widget child) {
    return Column(
      children: [
        _buildTopBar(isDark, user),
        Expanded(child: child),
      ],
    );
  }

  // ─── SCROLLABLE MENU (collapsing app bar) ──────────────
  /// App bar + search (+ group chips) stay fixed above the scrolling grid. The
  /// app bar holds its place and only collapses away once the grid is scrolled
  /// past [_kAppBarCollapseThreshold] — so it moves after a bit of scrolling,
  /// not from the very first pixel. When it collapses, the search slides up into
  /// its place; scrolling back near the top brings the app bar back.
  Widget _buildScrollableMenu(
    List<Item> groups,
    Item selected,
    List<CartItem> cart,
    bool isDark,
    bool showImages,
    UserProfile user,
    MenuTimingView timing,
  ) {
    // Searching with timings on looks across every group (out-of-time items
    // are greyed but can still be added), whichever view is active.
    final searchAcrossAll = timing.isConfigured && _searchQuery.isNotEmpty;
    return SafeArea(
      bottom: false,
      child: Column(
        children: [
          // App bar — collapsed (height → 0) once past the scroll threshold.
          AnimatedSize(
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: _appBarCollapsed
                ? const SizedBox(width: double.infinity)
                : _buildTopBar(isDark, user, safeArea: false),
          ),
          // Sticky search (+ group chips) — never scrolls; takes the app bar's
          // place once it collapses.
          if (timing.isConfigured)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
              child: Align(
                alignment: Alignment.centerLeft,
                child: MenuTimingChip(companyId: user.companyId),
              ),
            ),
          if (_groupView && !searchAcrossAll)
            _buildPosGroupSelector(groups, selected, isDark),
          _buildSearchBar(isDark),
          // Grid — the only scrolling area; its offset drives the collapse.
          Expanded(
            child: NotificationListener<ScrollNotification>(
              onNotification: _handleMenuScroll,
              child: (_groupView && !searchAcrossAll)
                  // Only the selected group's selling items.
                  ? _buildGroupVariantGrid(
                      selected,
                      cart,
                      isDark,
                      showImages,
                      timing,
                    )
                  // Every selling item across all groups.
                  : _buildAllVariantsGrid(
                      groups,
                      cart,
                      isDark,
                      showImages,
                      timing,
                    ),
            ),
          ),
        ],
      ),
    );
  }

  // Scroll past this many pixels to collapse the app bar; drop back below the
  // lower bound to bring it back. The gap is hysteresis so it doesn't flicker.
  static const double _kAppBarCollapseThreshold = 64;
  static const double _kAppBarExpandThreshold = 16;

  /// Toggles the app bar based on how far the grid has scrolled. Returns false
  /// so the notification keeps bubbling.
  bool _handleMenuScroll(ScrollNotification n) {
    if (n.metrics.axis != Axis.vertical) return false;
    final pixels = n.metrics.pixels;
    if (!_appBarCollapsed && pixels > _kAppBarCollapseThreshold) {
      setState(() => _appBarCollapsed = true);
    } else if (_appBarCollapsed && pixels < _kAppBarExpandThreshold) {
      setState(() => _appBarCollapsed = false);
    }
    return false;
  }

  // ─── TOP BAR ────────────────────────────────────────────
  Widget _buildTopBar(bool isDark, UserProfile user, {bool safeArea = true}) {
    final bar = Container(
      margin: const EdgeInsets.fromLTRB(10, 12, 10, 8),
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 10),
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkSurface : Colors.white,
        borderRadius: BorderRadius.circular(100),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.06),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Row(
        children: [
          // Logo / Store indicator
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [AppColors.primaryAmber, AppColors.primaryOrange],
              ),
              borderRadius: BorderRadius.circular(12),
              boxShadow: [
                BoxShadow(
                  color: AppColors.primaryOrange.withValues(alpha: 0.3),
                  blurRadius: 6,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: const Icon(
              Icons.restaurant_rounded,
              color: Colors.white,
              size: 18,
            ),
          ),
          const SizedBox(width: 12),

          // Text Details
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Rasabhojan',
                  style: GoogleFonts.outfit(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: isDark ? Colors.white : AppColors.textDark,
                    letterSpacing: -0.5,
                    height: 1.15,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Row(
                  children: [
                    StreamBuilder(
                      stream: Stream.periodic(const Duration(seconds: 1)),
                      builder: (context, _) {
                        final now = DateTime.now();
                        final h = now.hour % 12 == 0 ? 12 : now.hour % 12;
                        final m = now.minute.toString().padLeft(2, '0');
                        final ampm = now.hour < 12 ? 'AM' : 'PM';

                        final textStyle = GoogleFonts.inter(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: isDark
                              ? AppColors.textWhiteMuted
                              : AppColors.textDarkMuted,
                        );

                        Widget buildAnimText(String text) {
                          return AnimatedSwitcher(
                            duration: const Duration(milliseconds: 400),
                            transitionBuilder:
                                (Widget child, Animation<double> animation) {
                                  return FadeTransition(
                                    opacity: animation,
                                    child: SlideTransition(
                                      position:
                                          Tween<Offset>(
                                            begin: const Offset(0.0, -0.3),
                                            end: Offset.zero,
                                          ).animate(
                                            CurvedAnimation(
                                              parent: animation,
                                              curve: Curves.easeOutCubic,
                                            ),
                                          ),
                                      child: child,
                                    ),
                                  );
                                },
                            child: Text(
                              text,
                              key: ValueKey<String>(text),
                              style: textStyle,
                            ),
                          );
                        }

                        return Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            buildAnimText('$h'),
                            Text(':', style: textStyle),
                            buildAnimText(m),
                            Text(' $ampm', style: textStyle),
                          ],
                        );
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),

          // Right actions
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Theme Toggle
              _buildActionButton(
                isDark: isDark,
                icon: ref.watch(isDarkModeProvider)
                    ? Icons.light_mode_rounded
                    : Icons.dark_mode_rounded,
                onTap: () => ref.read(isDarkModeProvider.notifier).toggle(),
              ),
              const SizedBox(width: 8),

              // Group Toggle
              _buildActionButton(
                isDark: isDark,
                icon: Icons.category_rounded,
                isActive: _groupView,
                onTap: () => setState(() => _groupView = !_groupView),
              ),
              const SizedBox(width: 8),

              // Filter Toggle
              _buildActionButton(
                isDark: isDark,
                icon: Icons.tune_rounded,
                isActive: _showFilters,
                onTap: () => setState(() => _showFilters = !_showFilters),
                isPrimary: true,
              ),
            ],
          ),
        ],
      ),
    ).animate().fadeIn(duration: 300.ms);
    return safeArea ? SafeArea(bottom: false, child: bar) : bar;
  }

  Widget _buildActionButton({
    required bool isDark,
    required IconData icon,
    required VoidCallback onTap,
    bool isActive = false,
    bool isPrimary = false,
  }) {
    final bgColor = isActive || isPrimary
        ? (isDark ? AppColors.primaryAmber : AppColors.primaryOrange)
        : (isDark ? AppColors.darkCard : Colors.white);

    final iconColor = isActive || isPrimary
        ? Colors.white
        : (isDark ? AppColors.textWhiteMuted : AppColors.textDarkMuted);

    final borderColor = isActive || isPrimary
        ? Colors.transparent
        : (isDark ? AppColors.darkBorder : Colors.grey.shade300);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: borderColor),
            boxShadow: isActive || isPrimary
                ? [
                    BoxShadow(
                      color:
                          (isDark
                                  ? AppColors.primaryAmber
                                  : AppColors.primaryOrange)
                              .withValues(alpha: 0.3),
                      blurRadius: 8,
                      offset: const Offset(0, 3),
                    ),
                  ]
                : null,
          ),
          child: Icon(icon, size: 18, color: iconColor),
        ),
      ),
    );
  }

  Widget _buildFilterPanel(bool isDark) {
    return Container(
      width: 220,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkSurface : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDark ? AppColors.darkBorder : Colors.grey.shade200,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.1),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'Quick Actions',
            style: GoogleFonts.outfit(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: isDark ? Colors.white : AppColors.textDark,
            ),
          ),
          const SizedBox(height: 16),
          // Voice AI Toggle
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: AppColors.primaryOrange.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(
                      Icons.mic_rounded,
                      size: 16,
                      color: AppColors.primaryOrange,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    'Voice AI',
                    style: GoogleFonts.inter(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: isDark ? Colors.white : AppColors.textDark,
                    ),
                  ),
                ],
              ),
              Switch(
                value: _isVoiceAIEnabled,
                onChanged: (val) => setState(() => _isVoiceAIEnabled = val),
                activeThumbColor: AppColors.primaryOrange,
              ),
            ],
          ),
        ],
      ),
    ).animate().fadeIn(duration: 200.ms).slideY(begin: -0.05, end: 0);
  }

  // ─── SIDE TOGGLES ───────────────────────────────────────
  Widget _buildSideToggles(bool isTablet) {
    return Stack(
      children: [
        // Left Edge Toggle (Open Drawer) — pointless once the nav is a
        // permanent side panel on wide/web layouts, so hide it there.
        if (!context.isWideWindow)
          Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            child: Center(
              child: GestureDetector(
                onTap: () => _scaffoldKey.currentState?.openDrawer(),
                child: Container(
                  height: 60,
                  width: 14,
                  decoration: BoxDecoration(
                    color: AppColors.primaryOrange.withValues(alpha: 0.9),
                    borderRadius: const BorderRadius.horizontal(
                      right: Radius.circular(8),
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.1),
                        blurRadius: 4,
                        offset: const Offset(2, 0),
                      ),
                    ],
                  ),
                  child: Icon(
                    Icons.menu_rounded,
                    color: Colors.white,
                    size: 14,
                  ),
                ),
              ),
            ),
          ),
        // Right Edge Toggle (Visual cue ONLY)
        if (isTablet)
          Positioned(
            right: 0,
            top: 0,
            bottom: 0,
            child: Center(
              child: MouseRegion(
                cursor: SystemMouseCursors.resizeLeft,
                child: Container(
                  height: 60,
                  width: 6,
                  decoration: BoxDecoration(
                    color: AppColors.primaryOrange.withValues(alpha: 0.3),
                    borderRadius: const BorderRadius.horizontal(
                      left: Radius.circular(8),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  // ─── SKELETON LOADING GRID ──────────────────────────────
  Widget _buildSkeletonGrid(bool isDark) {
    final base = isDark
        ? Colors.white.withValues(alpha: 0.06)
        : Colors.black.withValues(alpha: 0.06);
    final highlight = isDark
        ? Colors.white.withValues(alpha: 0.12)
        : Colors.black.withValues(alpha: 0.11);

    Widget shimmerBox({double? width, double? height, double radius = 6}) {
      return Container(
            width: width,
            height: height,
            decoration: BoxDecoration(
              color: base,
              borderRadius: BorderRadius.circular(radius),
            ),
          )
          .animate(onPlay: (c) => c.repeat())
          .shimmer(
            duration: const Duration(milliseconds: 1200),
            color: highlight,
          );
    }

    Widget skeletonCard() {
      return Container(
        decoration: BoxDecoration(
          color: isDark ? AppColors.darkCard : AppColors.lightCard,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: isDark
                ? AppColors.darkBorder.withValues(alpha: 0.12)
                : AppColors.lightBorder.withValues(alpha: 0.2),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Image placeholder
            Expanded(child: shimmerBox(width: double.infinity, radius: 13)),
            // Text placeholders
            SizedBox(
              height: SimpleVariantTile.infoHeight,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    shimmerBox(width: double.infinity, height: 8),
                    const SizedBox(height: 6),
                    shimmerBox(width: 40, height: 8),
                  ],
                ),
              ),
            ),
          ],
        ),
      );
    }

    return GridView.builder(
      padding: const EdgeInsets.all(16),
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: _imageGridDelegate,
      itemCount: 24, // enough tiles to fill the screen
      itemBuilder: (_, __) => skeletonCard(),
    );
  }

  // ─── SEARCH BAR ─────────────────────────────────────────
  /// Sticky search field. It lives above the scrolling variant grid (so it
  /// never scrolls away) and is styled as a rounded pill to match the top bar,
  /// reading as part of the app-bar zone — especially when group view is off
  /// and the flat variant list scrolls underneath it.
  Widget _buildSearchBar(bool isDark) {
    final muted = isDark ? AppColors.textWhiteMuted : AppColors.textDarkMuted;
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 6),
      child: Container(
        height: kPosSearchPillHeight,
        decoration: BoxDecoration(
          color: isDark ? AppColors.darkSurface : Colors.white,
          borderRadius: BorderRadius.circular(100),
          border: Border.all(
            color: isDark ? AppColors.darkBorder : Colors.grey.shade200,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.05),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: TextField(
          controller: _searchController,
          focusNode: _searchFocusNode,
          textAlignVertical: TextAlignVertical.center,
          onChanged: (v) => setState(() => _searchQuery = v.toLowerCase()),
          style: GoogleFonts.inter(
            fontSize: 14,
            fontWeight: FontWeight.w500,
            color: isDark ? Colors.white : AppColors.textDark,
          ),
          decoration: InputDecoration(
            hintText: 'Search items...',
            hintStyle: GoogleFonts.inter(fontSize: 14, color: muted),
            prefixIcon: Icon(Icons.search_rounded, size: 20, color: muted),
            suffixIcon: _searchQuery.isNotEmpty
                ? IconButton(
                    icon: Icon(Icons.close_rounded, size: 18, color: muted),
                    onPressed: () {
                      _searchController.clear();
                      setState(() => _searchQuery = '');
                      // Drop focus so the cursor/keyboard dismiss on cancel.
                      FocusScope.of(context).unfocus();
                    },
                  )
                : null,
            isDense: true,
            filled: false,
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            contentPadding: const EdgeInsets.symmetric(horizontal: 4),
          ),
        ),
      ),
    );
  }

  // ─── ITEM GROUPS (active, sorted) ───────────────────────
  /// Active groups sorted by display order then name. Cached upstream by
  /// [itemGroupsProvider]; this only shapes the in-memory list.
  List<Item> _activeGroups(List<Item> items) {
    final groups = items.where((i) => i.isActive).toList()
      ..sort((a, b) {
        final byOrder = a.displayOrder.compareTo(b.displayOrder);
        return byOrder != 0
            ? byOrder
            : a.itemName.toLowerCase().compareTo(b.itemName.toLowerCase());
      });
    return groups;
  }

  /// Resolves the currently selected group from session state, defaulting to
  /// the first group. Persists the auto-selection after the frame so the
  /// choice is remembered for the session without mutating state mid-build.
  Item _effectiveGroup(List<Item> groups) {
    final selectedId = ref.watch(selectedPosGroupProvider);
    Item? match;
    if (selectedId != null) {
      for (final g in groups) {
        if (g.id == selectedId) {
          match = g;
          break;
        }
      }
    }
    final result = match ?? groups.first;
    if (selectedId != result.id) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          ref.read(selectedPosGroupProvider.notifier).select(result.id);
        }
      });
    }
    return result;
  }

  // ─── HORIZONTAL ITEM GROUP SELECTOR ─────────────────────
  Widget _buildPosGroupSelector(List<Item> groups, Item selected, bool isDark) {
    return Container(
      height: 46,
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: groups.length,
        itemBuilder: (context, index) {
          final g = groups[index];
          return ItemCategoryChip(
            label: g.itemName,
            isSelected: g.id == selected.id,
            onTap: () {
              if (g.id == selected.id) return;
              ref.read(selectedPosGroupProvider.notifier).select(g.id);
              // Clear search when switching groups for a clean view.
              if (_searchQuery.isNotEmpty) {
                _searchController.clear();
                setState(() => _searchQuery = '');
              }
            },
          );
        },
      ),
    );
  }

  // ─── VARIANT GRID (selling items of the selected group) ─
  Widget _buildGroupVariantGrid(
    Item group,
    List<CartItem> cart,
    bool isDark,
    bool showImages,
    MenuTimingView timing,
  ) {
    // Only active + available selling items, already sorted by the model.
    final variants = group.sellableVariants.where((v) {
      if (_searchQuery.isEmpty) return true;
      final name = v.isDefaultName ? group.itemName : v.variantName;
      return name.toLowerCase().contains(_searchQuery);
    }).toList();

    if (variants.isEmpty) return _buildEmptyState(isDark);

    return GridView.builder(
      // Scrolling the menu dismisses the search field's keyboard/cursor.
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: _gridPadding(cart),
      gridDelegate: _menuGridDelegate(showImages),
      itemCount: variants.length,
      itemBuilder: (context, index) {
        final v = variants[index];
        final cartItem = cart.firstWhere(
          (ci) => ci.item.id == group.id && ci.variant?.id == v.id,
          orElse: () => CartItem(item: group, variant: v, qty: 0),
        );

        return _animateOnce(
          '${group.id}:${v.id}',
          OutOfTimeMark(
            outOfTime: timing.isOutOfTime(group.id),
            child: _menuTile(
              name: v.isDefaultName ? group.itemName : v.variantName,
              // Pricing inheritance resolved by the group (single source).
              price: group.effectiveRateFor(v),
              foodType: v.foodType,
              imageUrl: v.imageUrl ?? group.imageUrl,
              cartCount: cartItem.qty,
              isAvailable: v.isActive && v.isAvailable,
              onTap: () => _triggerCartAnimation(group, v),
              onRemove: () => ref
                  .read(cartProvider(null).notifier)
                  .decrementQty(group.id, v.id),
              showImages: showImages,
            ),
          ),
          stagger: index,
        );
      },
    );
  }

  /// Grid delegate for the menu — image cards when [showImages], otherwise a
  /// denser list of compact (image-free) rows.
  SliverGridDelegate _menuGridDelegate(bool showImages) {
    if (showImages) return _imageGridDelegate;
    return const SliverGridDelegateWithMaxCrossAxisExtent(
      maxCrossAxisExtent: 260,
      mainAxisExtent: 72,
      crossAxisSpacing: 10,
      mainAxisSpacing: 10,
    );
  }

  /// Image cards keep a fixed size on every screen — the column count adapts
  /// to the available width instead of tiles stretching to fill it.
  static const _imageGridDelegate = SliverGridDelegateWithMaxCrossAxisExtent(
    maxCrossAxisExtent: 172,
    mainAxisExtent: 130 + SimpleVariantTile.infoHeight,
    crossAxisSpacing: 12,
    mainAxisSpacing: 12,
  );

  /// Returns the right tile for the current image preference.
  Widget _menuTile({
    required String name,
    required double price,
    required String foodType,
    String? imageUrl,
    required int cartCount,
    required bool isAvailable,
    required VoidCallback onTap,
    required VoidCallback onRemove,
    required bool showImages,
  }) {
    if (!showImages) {
      return CompactVariantTile(
        name: name,
        price: price,
        foodType: foodType,
        cartCount: cartCount,
        isAvailable: isAvailable,
        onTap: onTap,
      );
    }
    return SimpleVariantTile(
      name: name,
      price: price,
      foodType: foodType,
      imageUrl: imageUrl,
      cartCount: cartCount,
      isAvailable: isAvailable,
      onTap: onTap,
      onRemove: onRemove,
    );
  }

  // ─── ALL VARIANTS GRID (every selling item, no grouping) ─
  Widget _buildAllVariantsGrid(
    List<Item> groups,
    List<CartItem> cart,
    bool isDark,
    bool showImages,
    MenuTimingView timing,
  ) {
    // Flatten every sellable selling item across all groups, keeping its
    // owning group for pricing/image/food-type resolution.
    final List<(Item, ItemVariant)> all = [];
    for (final g in groups) {
      for (final v in g.sellableVariants) {
        final name = v.isDefaultName ? g.itemName : v.variantName;
        if (_searchQuery.isEmpty || name.toLowerCase().contains(_searchQuery)) {
          all.add((g, v));
        }
      }
    }

    if (all.isEmpty) return _buildEmptyState(isDark);

    return GridView.builder(
      // Scrolling the menu dismisses the search field's keyboard/cursor.
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: _gridPadding(cart),
      gridDelegate: _menuGridDelegate(showImages),
      itemCount: all.length,
      itemBuilder: (context, index) {
        final (group, v) = all[index];
        final cartItem = cart.firstWhere(
          (ci) => ci.item.id == group.id && ci.variant?.id == v.id,
          orElse: () => CartItem(item: group, variant: v, qty: 0),
        );

        return _animateOnce(
          '${group.id}:${v.id}',
          OutOfTimeMark(
            outOfTime: timing.isOutOfTime(group.id),
            child: _menuTile(
              name: v.isDefaultName ? group.itemName : v.variantName,
              price: group.effectiveRateFor(v),
              foodType: v.foodType,
              imageUrl: v.imageUrl ?? group.imageUrl,
              cartCount: cartItem.qty,
              isAvailable: v.isActive && v.isAvailable,
              onTap: () => _triggerCartAnimation(group, v),
              onRemove: () => ref
                  .read(cartProvider(null).notifier)
                  .decrementQty(group.id, v.id),
              showImages: showImages,
            ),
          ),
          stagger: index,
        );
      },
    );
  }

  /// Wraps a grid tile so its entrance animation plays only the first time the
  /// tile becomes visible. Once seen (tracked by [key]), the tile is returned
  /// as-is, so scrolling it back into view — or scrolling up — never replays
  /// the fade/scale. [stagger] adds a small one-time delay for a wave effect on
  /// the initial load, capped so later tiles don't wait noticeably.
  Widget _animateOnce(String key, Widget tile, {required int stagger}) {
    if (_animatedTiles.contains(key)) return tile;
    _animatedTiles.add(key);
    final delayMs = (15 * stagger).clamp(0, 300);
    return tile
        .animate()
        .fadeIn(delay: delayMs.ms)
        .scale(begin: const Offset(0.9, 0.9));
  }

  /// Grid padding that leaves room at the bottom so the last row isn't hidden
  /// behind the mobile billing bar (shown only when the cart has items on a
  /// non-tablet layout).
  EdgeInsets _gridPadding(List<CartItem> cart) {
    final mq = MediaQuery.of(context);
    final isTablet = mq.size.width > 800;
    final needsClearance = !isTablet && cart.isNotEmpty;
    final bottom = needsClearance ? 96.0 + mq.viewPadding.bottom : 16.0;
    return EdgeInsets.fromLTRB(16, 16, 16, bottom);
  }

  // ─── Responsive grid column count ───────────────────────
  bool _isNetworkError(Object e) {
    if (e is SocketException) return true;
    if (e is ApiException && e.type == ApiErrorType.network) return true;
    final msg = e.toString().toLowerCase();
    return msg.contains('socketexception') ||
        msg.contains('failed host lookup') ||
        msg.contains('network is unreachable') ||
        msg.contains('connection refused') ||
        msg.contains('no internet');
  }

  Widget _buildNetworkErrorState(Object e, bool isDark, UserProfile user) {
    final isNetwork = _isNetworkError(e);
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: (isNetwork ? AppColors.primaryOrange : AppColors.error)
                    .withValues(alpha: 0.1),
                shape: BoxShape.circle,
              ),
              child: Icon(
                isNetwork
                    ? Icons.wifi_off_rounded
                    : Icons.error_outline_rounded,
                size: 40,
                color: isNetwork ? AppColors.primaryOrange : AppColors.error,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              isNetwork ? 'No Internet Connection' : 'Failed to Load Items',
              style: GoogleFonts.inter(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: isDark ? AppColors.textWhite : AppColors.textDark,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 6),
            Text(
              isNetwork
                  ? 'Check your network and tap Retry'
                  : 'Something went wrong. Please try again.',
              style: GoogleFonts.inter(
                fontSize: 13,
                color: isDark
                    ? AppColors.textWhiteMuted
                    : AppColors.textDarkMuted,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            ElevatedButton.icon(
              onPressed: () =>
                  ref.invalidate(itemGroupsProvider(user.companyId)),
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: Text(
                'Retry',
                style: GoogleFonts.inter(
                  fontWeight: FontWeight.w700,
                  fontSize: 14,
                ),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primaryOrange,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(
                  horizontal: 28,
                  vertical: 12,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState(bool isDark) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.restaurant_menu_rounded,
            size: 48,
            color: isDark ? AppColors.textWhiteMuted : AppColors.textDarkMuted,
          ),
          const SizedBox(height: 12),
          Text(
            'No items found',
            style: GoogleFonts.inter(
              fontSize: 15,
              color: isDark
                  ? AppColors.textWhiteMuted
                  : AppColors.textDarkMuted,
            ),
          ),
        ],
      ),
    );
  }

  void _showBillingSheet(UserProfile user) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => Consumer(
        builder: (context, ref, child) {
          final cart = ref.watch(cartProvider(null));
          final cartNotifier = ref.read(cartProvider(null).notifier);
          final isDark = ref.watch(isDarkModeProvider);

          final mq = MediaQuery.of(context);
          return Container(
            height: mq.size.height * 0.88,
            decoration: BoxDecoration(
              color: isDark ? AppColors.darkSurface : AppColors.lightSurface,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(24),
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.2),
                  blurRadius: 20,
                  spreadRadius: 5,
                ),
              ],
            ),
            child: Column(
              children: [
                const SizedBox(height: 12),
                Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: isDark
                        ? Colors.white.withValues(alpha: 0.2)
                        : Colors.black.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                Expanded(
                  child: _buildBillingPanel(cart, cartNotifier, isDark, user),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  // ─── DESKTOP BILL PANEL (auto show / manual hide) ─────
  /// Menu + sliding bill panel. The panel moves with a transform (cheap), and
  /// the menu's right inset flips only at the start of opening / end of
  /// closing, which keeps the slide smooth.
  Widget _buildBody({
    required bool desktopCart,
    required Widget menu,
    required List<CartItem> cart,
    required CartNotifier cartNotifier,
    required bool isDark,
    required UserProfile user,
  }) {
    if (!desktopCart) return menu;
    final visible = cart.isNotEmpty && !_cartPanelCollapsed;
    // Opening: reserve space immediately so the panel slides into it.
    if (visible) _cartPanelReserved = true;
    return Stack(
      children: [
        Positioned(
          left: 0,
          top: 0,
          bottom: 0,
          right: _cartPanelReserved ? _cartPanelWidth : 0,
          child: menu,
        ),
        Positioned(
          right: 0,
          top: 0,
          bottom: 0,
          width: _cartPanelWidth,
          child: _buildDesktopCartPanel(
            visible,
            cart,
            cartNotifier,
            isDark,
            user,
          ),
        ),
        _buildCartExpandHandle(cart, isDark),
      ],
    );
  }

  Widget _buildDesktopCartPanel(
    bool visible,
    List<CartItem> cart,
    CartNotifier cartNotifier,
    bool isDark,
    UserProfile user,
  ) {
    return IgnorePointer(
      ignoring: !visible,
      child: AnimatedSlide(
        offset: visible ? Offset.zero : const Offset(1, 0),
        duration: _cartPanelDuration,
        curve: visible ? Curves.easeOutCubic : Curves.easeInCubic,
        onEnd: () {
          if (!visible && _cartPanelReserved && mounted) {
            setState(() => _cartPanelReserved = false);
          }
        },
        child: RepaintBoundary(
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: isDark ? AppColors.darkSurface : AppColors.lightSurface,
              border: Border(
                left: BorderSide(
                  color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
                ),
              ),
            ),
            child: _buildBillingPanel(
              cart,
              cartNotifier,
              isDark,
              user,
              onCollapse: () => setState(() => _cartPanelCollapsed = true),
            ),
          ),
        ),
      ),
    );
  }

  /// Edge tab — appears only after the user hid the panel with its hide
  /// button, and only once the panel has fully slid away.
  Widget _buildCartExpandHandle(List<CartItem> cart, bool isDark) {
    final show = cart.isNotEmpty && _cartPanelCollapsed && !_cartPanelReserved;
    final accent = isDark ? AppColors.primaryAmber : AppColors.primaryOrange;
    final count = cart.fold<int>(0, (sum, ci) => sum + ci.qty);
    const radius = BorderRadius.horizontal(left: Radius.circular(16));
    return Positioned(
      right: 0,
      top: 0,
      bottom: 0,
      child: Center(
        child: IgnorePointer(
          ignoring: !show,
          child: AnimatedSlide(
            offset: show ? Offset.zero : const Offset(1, 0),
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            child: Material(
              color: accent,
              elevation: show ? 6 : 0,
              borderRadius: radius,
              child: InkWell(
                borderRadius: radius,
                onTap: () => setState(() => _cartPanelCollapsed = false),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 14,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.chevron_left_rounded,
                        color: Colors.white,
                      ),
                      const SizedBox(height: 6),
                      const Icon(
                        Icons.receipt_long_rounded,
                        color: Colors.white,
                        size: 20,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '$count',
                        style: GoogleFonts.inter(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                          fontSize: 13,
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
    );
  }

  /// Tinted square button in the bill header that slides the panel away.
  Widget _buildHideBillButton(bool isDark, VoidCallback onCollapse) {
    final accent = isDark ? AppColors.primaryAmber : AppColors.primaryOrange;
    final radius = BorderRadius.circular(10);
    return Tooltip(
      message: 'Hide bill',
      child: Material(
        color: accent.withValues(alpha: 0.1),
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(color: accent.withValues(alpha: 0.35)),
        ),
        child: InkWell(
          borderRadius: radius,
          onTap: onCollapse,
          hoverColor: accent.withValues(alpha: 0.12),
          splashColor: accent.withValues(alpha: 0.2),
          child: SizedBox(
            width: 34,
            height: 34,
            child: Icon(
              Icons.keyboard_double_arrow_right_rounded,
              size: 18,
              color: accent,
            ),
          ),
        ),
      ),
    );
  }

  // ─── BILLING PANEL ─────────────────────────────────────
  Widget _buildBillingPanel(
    List<CartItem> cart,
    CartNotifier cartNotifier,
    bool isDark,
    UserProfile user, {
    VoidCallback? onCollapse,
  }) {
    final discount = ref.watch(discountProvider);
    final subtotal = cart.fold<double>(0, (sum, ci) => sum + ci.total);
    final discountAmount = subtotal * (discount / 100);
    final total = subtotal - discountAmount;
    final mq = MediaQuery.of(context);
    final sw = mq.size.width;
    final navBottom = mq.viewPadding.bottom;
    final compact = sw < 400;
    final hp = compact ? 14.0 : 20.0; // horizontal padding
    final vp = compact ? 12.0 : 16.0; // vertical padding for header/sections

    return Column(
      children: [
        // Header
        Container(
          padding: EdgeInsets.fromLTRB(hp, vp + 4, hp - 4, vp),
          decoration: BoxDecoration(
            color: isDark ? AppColors.darkSurface : AppColors.lightSurface,
            border: Border(
              bottom: BorderSide(
                color: isDark
                    ? AppColors.darkBorder.withValues(alpha: 0.2)
                    : AppColors.lightBorder.withValues(alpha: 0.3),
              ),
            ),
          ),
          child: Row(
            children: [
              Container(
                padding: EdgeInsets.all(compact ? 6 : 8),
                decoration: BoxDecoration(
                  color:
                      (isDark
                              ? AppColors.primaryAmber
                              : AppColors.primaryOrange)
                          .withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(
                  Icons.receipt_long_rounded,
                  size: compact ? 15 : 18,
                  color: isDark
                      ? AppColors.primaryAmber
                      : AppColors.primaryOrange,
                ),
              ),
              SizedBox(width: compact ? 8 : 12),
              Text(
                'Current Bill',
                style: GoogleFonts.inter(
                  fontSize: compact ? 15 : 17,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.5,
                ),
              ),
              const Spacer(),
              if (cart.isNotEmpty)
                TextButton.icon(
                  onPressed: () => cartNotifier.clear(),
                  icon: Icon(
                    Icons.delete_outline_rounded,
                    size: compact ? 14 : 16,
                  ),
                  label: Text(
                    'Clear',
                    style: GoogleFonts.inter(
                      fontSize: compact ? 11 : 12,
                      color: AppColors.error,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  style: TextButton.styleFrom(
                    foregroundColor: AppColors.error,
                    padding: EdgeInsets.symmetric(
                      horizontal: compact ? 8 : 12,
                      vertical: compact ? 6 : 8,
                    ),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                ),
              if (onCollapse != null) ...[
                SizedBox(width: compact ? 4 : 8),
                _buildHideBillButton(isDark, onCollapse),
              ],
            ],
          ),
        ),

        // Cart items
        Expanded(
          child: cart.isEmpty
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.add_shopping_cart_rounded,
                        size: 36,
                        color: isDark
                            ? AppColors.textWhiteMuted.withValues(alpha: 0.3)
                            : AppColors.textDarkMuted.withValues(alpha: 0.3),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Tap items to add',
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          color: isDark
                              ? AppColors.textWhiteMuted.withValues(alpha: 0.5)
                              : AppColors.textDarkMuted.withValues(alpha: 0.5),
                        ),
                      ),
                    ],
                  ),
                )
              : ListView.builder(
                  padding: EdgeInsets.symmetric(
                    horizontal: compact ? 8 : 12,
                    vertical: 6,
                  ),
                  itemCount: cart.length,
                  itemBuilder: (context, index) {
                    final ci = cart[index];
                    return CartItemRow(
                      cartItem: ci,
                      onIncrement: () => ref
                          .read(cartProvider(null).notifier)
                          .incrementQty(ci.item.id, ci.variant?.id),
                      onDecrement: () => ref
                          .read(cartProvider(null).notifier)
                          .decrementQty(ci.item.id, ci.variant?.id),
                      onRemove: () => ref
                          .read(cartProvider(null).notifier)
                          .removeItem(ci.item.id, ci.variant?.id),
                    );
                  },
                ),
        ),

        // Totals + Actions
        // navBottom ensures payment buttons never hide behind device nav bar
        if (cart.isNotEmpty)
          Container(
            padding: EdgeInsets.fromLTRB(hp, vp, hp, vp + navBottom),
            decoration: BoxDecoration(
              color: isDark ? AppColors.darkElevated : AppColors.lightSurface,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(24),
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.12),
                  blurRadius: 20,
                  offset: const Offset(0, -6),
                ),
              ],
              border: Border(
                top: BorderSide(
                  color: isDark
                      ? AppColors.darkBorder.withValues(alpha: 0.1)
                      : AppColors.lightBorder.withValues(alpha: 0.2),
                ),
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Discount row
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Discount',
                      style: GoogleFonts.inter(fontSize: compact ? 12 : 13),
                    ),
                    SizedBox(
                      width: 72,
                      child: StatefulBuilder(
                        builder: (fieldContext, refresh) => TextField(
                        readOnly: !_mayDiscount,
                        onTap: () async {
                          if (_mayDiscount) return;
                          if (await ensureAccess(fieldContext, 'pos.discount') &&
                              mounted) {
                            refresh(() => _discountApproved = true);
                          }
                        },
                        keyboardType: TextInputType.number,
                        style: GoogleFonts.inter(fontSize: compact ? 12 : 13),
                        decoration: InputDecoration(
                          hintText: '0%',
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 6,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                        onChanged: (v) {
                          final d = double.tryParse(v) ?? 0;
                          ref.read(discountProvider.notifier).setDiscount(d);
                        },
                      ),
                      ),
                    ),
                  ],
                ),
                SizedBox(height: compact ? 8 : 10),
                _totalRow('Subtotal', subtotal, isDark, compact: compact),
                if (discount > 0)
                  _totalRow(
                    'Discount (${discount.toStringAsFixed(0)}%)',
                    -discountAmount,
                    isDark,
                    isNeg: true,
                    compact: compact,
                  ),
                Divider(height: compact ? 12 : 16),
                _totalRow(
                  'Total',
                  total,
                  isDark,
                  isBold: true,
                  compact: compact,
                ),
                SizedBox(height: compact ? 10 : 14),
                // Payment buttons — rebuild on processing changes so the
                // tapped button shows a spinner and the rest disable.
                ValueListenableBuilder<String?>(
                  valueListenable: _processingPayment,
                  builder: (context, processing, _) {
                    return Row(
                      children: [
                        _paymentButton(
                          'Cash',
                          Icons.payments_rounded,
                          AppColors.success,
                          compact,
                          () => _completeBill('CASH', total, cart, user),
                          loading: processing == 'CASH',
                        ),
                        SizedBox(width: compact ? 6 : 8),
                        _paymentButton(
                          'UPI',
                          Icons.qr_code_rounded,
                          AppColors.info,
                          compact,
                          () => _completeBill('UPI', total, cart, user),
                          loading: processing == 'UPI',
                        ),
                        SizedBox(width: compact ? 6 : 8),
                        _paymentButton(
                          'Card',
                          Icons.credit_card_rounded,
                          AppColors.warning,
                          compact,
                          () => _completeBill('CARD', total, cart, user),
                          loading: processing == 'CARD',
                        ),
                      ],
                    );
                  },
                ),
              ],
            ),
          ).animate().fadeIn(duration: 200.ms),
      ],
    );
  }

  Widget _totalRow(
    String label,
    double amount,
    bool isDark, {
    bool isBold = false,
    bool isNeg = false,
    bool compact = false,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: GoogleFonts.inter(
              fontSize: isBold
                  ? (compact ? 14.0 : 16.0)
                  : (compact ? 11.0 : 13.0),
              fontWeight: isBold ? FontWeight.w800 : FontWeight.w400,
            ),
          ),
          Text(
            '${isNeg ? "-" : ""}₹${amount.abs().toStringAsFixed(0)}',
            style: GoogleFonts.inter(
              fontSize: isBold ? 18 : 13,
              fontWeight: isBold ? FontWeight.w800 : FontWeight.w500,
              color: isNeg
                  ? AppColors.error
                  : (isBold
                        ? (isDark
                              ? AppColors.primaryAmber
                              : AppColors.primaryOrange)
                        : null),
            ),
          ),
        ],
      ),
    );
  }

  Widget _paymentButton(
    String label,
    IconData icon,
    Color color,
    bool compact,
    VoidCallback onTap, {
    bool loading = false,
  }) {
    // Only the button being saved greys out; the others stay colored.
    // Re-entrancy is still blocked by the guard in _completeBill.
    return Expanded(
      child: ElevatedButton.icon(
        onPressed: loading ? null : onTap,
        icon: loading
            ? SizedBox(
                width: compact ? 14 : 17,
                height: compact ? 14 : 17,
                child: const CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.white,
                ),
              )
            : Icon(icon, size: compact ? 14 : 17),
        label: Text(
          loading ? 'Saving…' : label,
          style: GoogleFonts.inter(
            fontSize: compact ? 11 : 13,
            fontWeight: FontWeight.w700,
          ),
        ),
        style: ElevatedButton.styleFrom(
          backgroundColor: color,
          foregroundColor: Colors.white,
          padding: EdgeInsets.symmetric(vertical: compact ? 10 : 13),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
      ),
    );
  }

  Future<void> _completeBill(
    String paymentMode,
    double total,
    List<CartItem> cart,
    UserProfile user,
  ) async {
    if (!await ensureAccess(context, 'pos.bill') || !mounted) return;
    // Guard against double-tap while a bill is already saving.
    if (_processingPayment.value != null) return;
    _processingPayment.value = paymentMode;

    final discount = ref.read(discountProvider);
    final subtotal = cart.fold<double>(0, (sum, ci) => sum + ci.total);
    final discountAmount = subtotal * (discount / 100);
    String money(double v) => '₹${v.toStringAsFixed(2)}';
    final slipTable = [
      ['Item', 'Qty', 'Rate', 'Amt'],
      for (final ci in cart)
        [
          ci.itemName,
          '${ci.qty}',
          ci.rate.toStringAsFixed(2),
          ci.total.toStringAsFixed(2),
        ],
    ];
    final tax = total - subtotal + discountAmount;

    try {
      await safeApiCall(
        () => Backend.createBill(
          companyId: user.companyId,
          billedBy: user.id,
          subtotal: subtotal,
          discountAmount: discountAmount,
          totalAmount: total,
          paymentMode: paymentMode,
          billItems: cart
              .map(
                (ci) => {
                  'item_id': ci.item.id,
                  'variant_id': ci.variant?.id,
                  'qty': ci.qty,
                  'rate': ci.rate,
                  'item_name': ci.itemName,
                  'hsn_code': ci.variant?.hsnCode ?? ci.item.hsnCode,
                  'gst_rate': ci.variant?.gstRate ?? ci.item.gstRate,
                  'is_taxable': ci.item.isTaxable,
                  'discount_item': 0,
                  'notes': ci.notes,
                },
              )
              .toList(),
        ),
        timeout: const Duration(seconds: 20),
      );

      ref.read(cartProvider(null).notifier).clear();
      ref.read(discountProvider.notifier).reset();
      _discountApproved = false;

      if (mounted) {
        // Close the billing host (modal bottom sheet or end-drawer) so the
        // panel doesn't linger empty after a successful sale.
        final navigator = Navigator.of(context);
        if (navigator.canPop()) navigator.pop();
        showSavedDialog(
          context,
          message: 'Bill created via $paymentMode.',
          slipTitle: 'Bill',
          table: slipTable,
          summary: [
            ('Subtotal', money(subtotal)),
            (
              'Discount (${discount.toStringAsFixed(discount % 1 == 0 ? 0 : 2)}%)',
              '- ${money(discountAmount)}',
            ),
            if (tax >= 0.01) ('Tax', money(tax)),
          ],
          total: ('TOTAL', money(total)),
          details: [('Payment', paymentMode)],
        );
      }
    } catch (e) {
      if (mounted) AppFeedback.toastError(context, e);
    } finally {
      _processingPayment.value = null;
    }
  }

  // ─── MOBILE BILLING BAR ───────────────────────────────-
  Widget _buildMobileOrderPanel(List<CartItem> cart, UserProfile user) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final total = cart.fold<double>(0, (sum, ci) => sum + ci.total);
    return Container(
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkElevated : AppColors.lightSurface,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.1),
            blurRadius: 10,
            offset: const Offset(0, -4),
          ),
        ],
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          16,
          10,
          16,
          10 + MediaQuery.viewPaddingOf(context).bottom,
        ),
        child: Row(
          children: [
            Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${cart.length} item${cart.length == 1 ? '' : 's'}',
                  style: GoogleFonts.inter(
                    fontSize: 11,
                    color: isDark
                        ? AppColors.textWhiteMuted
                        : AppColors.textDarkMuted,
                  ),
                ),
                Text(
                  '₹${total.toStringAsFixed(0)}',
                  style: GoogleFonts.inter(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: isDark
                        ? AppColors.primaryAmber
                        : AppColors.primaryOrange,
                  ),
                ),
              ],
            ),
            const Spacer(),
            ElevatedButton.icon(
              onPressed: () => _showBillingSheet(user),
              icon: const Icon(Icons.receipt_long_rounded, size: 15),
              label: Text(
                'View Bill',
                style: GoogleFonts.inter(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
              style: ElevatedButton.styleFrom(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ─── CART ANIMATION TRIGGER ────────────────────────────
  void _triggerCartAnimation(Item item, ItemVariant? variant) {
    final cartNotifier = ref.read(cartProvider(null).notifier);
    cartNotifier.addItem(item, variant);

    final now = DateTime.now();
    _lastAddEvent = now;
    final displayName =
        (variant == null || variant.variantName.toLowerCase() == 'default')
        ? item.itemName
        : variant.variantName;

    setState(() {
      _lastAddedItemName = displayName;
      _showCartAnimation = true;
      _isCartExpanded = false;
    });

    // Sequence:
    // 1. Move into view (handled by flutter_animate automatically via build)
    // 2. Wait 400ms then expand
    Future.delayed(const Duration(milliseconds: 400), () {
      if (_lastAddEvent == now && mounted) {
        setState(() => _isCartExpanded = true);
      }
    });

    // 3. Hide after 3 seconds
    Future.delayed(const Duration(milliseconds: 3000), () {
      if (_lastAddEvent == now && mounted) {
        setState(() => _showCartAnimation = false);
      }
    });
  }

  Widget _buildCartAnimationOverlay(List<CartItem> cart, UserProfile user) {
    if (cart.isEmpty) return const SizedBox.shrink();

    final totalQty = cart.fold<int>(0, (sum, ci) => sum + ci.qty);
    final subtotal = cart.fold<double>(0, (sum, ci) => sum + ci.total);

    final mq = MediaQuery.of(context);
    final sw = mq.size.width;
    final isNarrow = sw < 400;
    // Position overlay above the compact panel (~50dp content + 10+10 padding + nav bar)
    final panelH = 70 + mq.viewPadding.bottom;

    return Positioned(
      bottom: panelH + 8,
      left: sw * 0.08,
      right: sw * 0.08,
      child: Center(
        child:
            AnimatedContainer(
                  duration: const Duration(milliseconds: 400),
                  curve: Curves.elasticOut,
                  padding: EdgeInsets.symmetric(
                    horizontal: isNarrow ? 12 : 16,
                    vertical: isNarrow ? 8 : 10,
                  ),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [AppColors.primaryAmber, AppColors.primaryOrange],
                    ),
                    borderRadius: BorderRadius.circular(20),
                    boxShadow: [
                      BoxShadow(
                        color: AppColors.primaryOrange.withValues(alpha: 0.35),
                        blurRadius: 12,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Main row (Always visible)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            padding: const EdgeInsets.all(3),
                            decoration: const BoxDecoration(
                              color: Colors.white,
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              Icons.shopping_basket_rounded,
                              color: AppColors.primaryOrange,
                              size: 13,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              'Added ${_lastAddedItemName ?? 'Item'}',
                              style: GoogleFonts.inter(
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                                fontSize: isNarrow ? 11 : 12,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),

                      // Expanded content
                      AnimatedSize(
                        duration: const Duration(milliseconds: 300),
                        curve: Curves.easeInOut,
                        child: _isCartExpanded
                            ? Container(
                                padding: const EdgeInsets.only(top: 8),
                                margin: const EdgeInsets.only(top: 8),
                                decoration: BoxDecoration(
                                  border: Border(
                                    top: BorderSide(
                                      color: Colors.white.withValues(
                                        alpha: 0.3,
                                      ),
                                    ),
                                  ),
                                ),
                                child: InkWell(
                                  onTap: () => _showBillingSheet(user),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            '$totalQty ITEMS IN CART',
                                            style: GoogleFonts.inter(
                                              color: Colors.white.withValues(
                                                alpha: 0.8,
                                              ),
                                              fontSize: 9,
                                              fontWeight: FontWeight.w800,
                                              letterSpacing: 0.4,
                                            ),
                                          ),
                                          Text(
                                            '₹${subtotal.toStringAsFixed(0)} total',
                                            style: GoogleFonts.inter(
                                              color: Colors.white,
                                              fontSize: isNarrow ? 10 : 11,
                                              fontWeight: FontWeight.w900,
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(width: 16),
                                      Text(
                                        'VIEW BILL',
                                        style: GoogleFonts.inter(
                                          color: Colors.white,
                                          fontSize: isNarrow ? 9 : 10,
                                          fontWeight: FontWeight.w900,
                                          letterSpacing: 0.3,
                                        ),
                                      ),
                                      const SizedBox(width: 2),
                                      const Icon(
                                        Icons.arrow_forward_ios_rounded,
                                        color: Colors.white,
                                        size: 9,
                                      ),
                                    ],
                                  ),
                                ),
                              )
                            : const SizedBox.shrink(),
                      ),
                    ],
                  ),
                )
                .animate()
                .slideY(
                  begin: 1.5,
                  end: 0,
                  duration: const Duration(milliseconds: 500),
                  curve: Curves.easeOutBack,
                )
                .fadeIn(duration: const Duration(milliseconds: 300))
                .shimmer(
                  delay: const Duration(milliseconds: 600),
                  duration: const Duration(milliseconds: 1000),
                ),
      ),
    );
  }

  // ─── UNIQUE LEFT MENU (GLASS & GLOW) ──────────────────────────────────
  Widget _buildLeftMenu(bool isDark, UserProfile user) {
    return Container(
      width: 280,
      margin: const EdgeInsets.fromLTRB(16, 24, 0, 24),
      decoration: BoxDecoration(
        color: isDark
            ? AppColors.darkSurface.withValues(alpha: 0.6)
            : Colors.white.withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(32),
        border: Border.all(
          color: isDark
              ? Colors.white.withValues(alpha: 0.08)
              : Colors.black.withValues(alpha: 0.05),
          width: 1.5,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.15),
            blurRadius: 30,
            offset: const Offset(10, 10),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(32),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
          child: Column(
            children: [
              // Header
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 32, 20, 24),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [
                            AppColors.primaryAmber,
                            AppColors.primaryOrange,
                          ],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: AppColors.primaryOrange.withValues(
                              alpha: 0.4,
                            ),
                            blurRadius: 12,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: const Icon(
                        Icons.flash_on_rounded,
                        color: Colors.white,
                        size: 24,
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            user.fullName,
                            style: GoogleFonts.outfit(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              color: isDark ? Colors.white : AppColors.textDark,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            user.role,
                            style: GoogleFonts.inter(
                              fontSize: 13,
                              color: isDark
                                  ? AppColors.textWhiteMuted
                                  : AppColors.textDarkMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Divider(
                  height: 1,
                  color: isDark
                      ? Colors.white.withValues(alpha: 0.1)
                      : Colors.black.withValues(alpha: 0.05),
                ),
              ),
              const SizedBox(height: 16),
              // Menu Items
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  physics: const BouncingScrollPhysics(),
                  children: [
                    _buildAnimatedMenuItem(
                      Icons.dashboard_rounded,
                      'Dashboard',
                      0,
                      isDark,
                      true,
                    ),
                    _buildAnimatedMenuItem(
                      Icons.receipt_long_rounded,
                      'Orders',
                      1,
                      isDark,
                      false,
                    ),
                    _buildAnimatedMenuItem(
                      Icons.inventory_2_rounded,
                      'Inventory',
                      2,
                      isDark,
                      false,
                    ),
                    _buildAnimatedMenuItem(
                      Icons.people_rounded,
                      'Customers',
                      3,
                      isDark,
                      false,
                    ),
                    _buildAnimatedMenuItem(
                      Icons.bar_chart_rounded,
                      'Reports',
                      4,
                      isDark,
                      false,
                    ),
                    _buildAnimatedMenuItem(
                      Icons.settings_rounded,
                      'Settings',
                      5,
                      isDark,
                      false,
                    ),
                  ],
                ),
              ),
              // Footer
              Padding(
                padding: const EdgeInsets.all(20),
                child: _buildAnimatedMenuItem(
                  Icons.logout_rounded,
                  'Sign Out',
                  6,
                  isDark,
                  false,
                  isDestructive: true,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAnimatedMenuItem(
    IconData icon,
    String title,
    int index,
    bool isDark,
    bool isActive, {
    bool isDestructive = false,
  }) {
    final color = isDestructive
        ? AppColors.error
        : (isActive
              ? AppColors.primaryOrange
              : (isDark ? AppColors.textWhiteMuted : AppColors.textDarkMuted));

    final bgColor = isActive
        ? AppColors.primaryOrange.withValues(alpha: 0.1)
        : (isDestructive
              ? AppColors.error.withValues(alpha: 0.05)
              : Colors.transparent);

    return Container(
          margin: const EdgeInsets.only(bottom: 4),
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: BorderRadius.circular(16),
          ),
          child: ListTile(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            leading: Icon(icon, color: color, size: 22),
            title: Text(
              title,
              style: GoogleFonts.inter(
                fontWeight: isActive ? FontWeight.w700 : FontWeight.w500,
                fontSize: 14,
                color: isDestructive
                    ? AppColors.error
                    : (isDark ? Colors.white : AppColors.textDark),
              ),
            ),
            onTap: () {},
          ),
        )
        .animate()
        .fadeIn(delay: (50 * index).ms)
        .slideX(
          begin: -0.2,
          end: 0,
          curve: Curves.easeOutQuad,
          duration: 400.ms,
        );
  }
}

/// Fixed height of the search pill, so the search row keeps a stable size as
/// the app bar above it collapses and expands.
const double kPosSearchPillHeight = 46;
