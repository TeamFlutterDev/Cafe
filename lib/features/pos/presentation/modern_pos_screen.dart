import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../../../core/access/access_guard.dart';
import '../../../core/backend/backend.dart';
import '../../../core/services/local_parser_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/api_helper.dart';
import '../../../core/utils/first_letter_caps_formatter.dart';
import '../../../core/widgets/pos_widgets.dart';
import '../../../core/widgets/saved_dialog.dart';
import '../../../core/widgets/shell_notifications.dart';
import '../../../core/widgets/window_class.dart';
import '../../../models/access.dart';
import '../../../models/buffet_session.dart';
import '../../../models/company_settings.dart';
import '../../../models/counter_billing.dart';
import '../../../models/master_lists.dart';
import '../../../models/menu_timing.dart';
import '../../../models/models.dart';
import '../../../models/session_item_closure.dart';
import '../../../providers/providers.dart';
import '../../cash_counter/widgets/session_item_closure_pane.dart';
import '../../printing/bill_printing.dart';
import '../../printing/kot_routing.dart';
import '../../printing/print_coordinator.dart';
import '../../printing/printing_providers.dart';
import '../../orders/widgets/menu_highlight.dart';
import '../../printing/receipt_layouts.dart';
import '../models/pos_terminal_state.dart';
import '../widgets/menu_timing_chip.dart';
import '../widgets/pos_order_drawer.dart';
import '../widgets/pos_top_bar.dart';
import 'package:cafe/core/widgets/money_text.dart';

/// Main POS Terminal (`ModernPosScreen`)
/// Left: Top command bar (with Morning/Afternoon/Dinner chooser) + responsive
/// item grid | Right: auto-opening Quick Order / Billing drawer.
class ModernPosScreen extends ConsumerStatefulWidget {
  const ModernPosScreen({super.key});

  @override
  ConsumerState<ModernPosScreen> createState() => _ModernPosScreenState();
}

class _ModernPosScreenState extends ConsumerState<ModernPosScreen> {
  final _searchController = TextEditingController();
  final _searchFocusNode = FocusNode();
  final _terminalFocusNode = FocusNode();
  late final _highlight = MenuHighlight(_searchController);
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();

  String _searchQuery = '';
  String? _selectedGroupId; // null = All Items
  bool _groupView = true;
  PosDietFilter _dietFilter = PosDietFilter.all;

  // Desktop drawer state (auto-opens on first added item unless collapsed)
  bool _cartPanelCollapsed = false;
  bool _cartPanelReserved = false;
  bool _pinDrawer = false;
  static const double _cartPanelWidth = 404;
  static const Duration _cartPanelDuration = Duration(milliseconds: 260);

  // Quick controls popover
  bool _showFilters = false;

  // Order & Print Drawer state
  PosOrderType _orderType = PosOrderType.quick;
  CafeTable? _selectedTable;
  int _pax = 2;
  String _customerName = '';
  String _orderNote = '';

  bool _autoPrintBill = true;
  bool _autoPrintKot = false;
  bool _packingEnabled = false;
  bool _serviceEnabled = false;
  bool _showGstAndCash = true;

  DiscountKind _discountKind = DiscountKind.percent;
  double _discountValue = 0;
  bool _discountApproved = false;

  final ValueNotifier<String?> _processingPayment = ValueNotifier<String?>(
    null,
  );

  // The phone order sheet is its own route, so this screen's setState does not
  // rebuild it. Bumped on every setState to keep the open sheet live.
  final ValueNotifier<int> _sheetRevision = ValueNotifier<int>(0);

  // Memoized catalog & visible-grid cache so cart +/- taps don't re-sort 400+ items.
  List<Item>? _cachedSourceItems;
  List<ItemCategory>? _cachedCategories;
  List<Item>? _cachedAllGroups;
  Map<String, Color>? _cachedAllGroupColors;
  String? _cachedFilterKey;
  List<Item>? _cachedTimingGroups;
  Map<String, Color>? _cachedTimingGroupColors;
  List<PosSellableEntry>? _cachedVisibleEntries;
  Map<String, int>? _cachedGroupCounts;
  int _cachedTotalDietCount = 0;

  // Voice AI state
  final SpeechToText _speechToText = SpeechToText();
  bool _isListening = false;
  bool _isProcessingAI = false;
  bool _isVoiceAIEnabled = false;
  String _lastWords = '';
  final _localParser = LocalParserService();

  @override
  void setState(VoidCallback fn) {
    super.setState(fn);
    _sheetRevision.value++;
  }

  @override
  void initState() {
    super.initState();
    _initSpeech();
    _searchFocusNode.addListener(() {
      if (mounted) setState(() {});
    });
  }

  Future<void> _initSpeech() async {
    try {
      await _speechToText.initialize();
    } catch (_) {}
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _searchController.dispose();
    _searchFocusNode.dispose();
    _terminalFocusNode.dispose();
    _highlight.dispose();
    _processingPayment.dispose();
    _sheetRevision.dispose();
    _speechToText.cancel();
    super.dispose();
  }

  bool _canDiscountFor(Access access, CompanySettings settings) {
    final companyAllows =
        settings.allowCustomDiscount || settings.discountPresets.isNotEmpty;
    return companyAllows && access.can('pos.discount');
  }

  void _startListening() async {
    await _speechToText.listen(onResult: _onSpeechResult);
    if (mounted) setState(() => _isListening = true);
  }

  void _stopListening() async {
    await _speechToText.stop();
    if (!mounted) return;
    setState(() => _isListening = false);
    if (_lastWords.isNotEmpty && _isVoiceAIEnabled) {
      await _processVoiceOrder(_lastWords);
    }
  }

  void _onSpeechResult(dynamic result) {
    setState(() => _lastWords = result.recognizedWords as String);
  }

  Future<void> _processVoiceOrder(String text) async {
    if (text.isEmpty) return;
    setState(() => _isProcessingAI = true);
    try {
      final user = ref.read(authStateProvider).value;
      if (user == null) return;
      final items = ref.read(allItemsProvider(user.companyId)).value ?? [];
      final orders = _localParser.parseOrder(text, items);
      if (orders.isNotEmpty) {
        _applyVoiceOrderToCart(orders, items);
      }
    } finally {
      if (mounted) setState(() => _isProcessingAI = false);
    }
  }

  void _applyVoiceOrderToCart(List<dynamic> orders, List<Item> items) {
    final notifier = ref.read(cartProvider(null).notifier);
    for (final order in orders) {
      final itemName = (order['item'] as String).toLowerCase().trim();
      final qty = (order['qty'] as num).toInt();

      Item? matchedItem;
      ItemVariant? matchedVariant;

      for (final item in items) {
        if (item.itemName.toLowerCase().trim() == itemName) {
          matchedItem = item;
          matchedVariant = item.defaultVariant;
          break;
        }
        if (item.hasVariants) {
          for (final v in item.variants) {
            if (v.variantName.toLowerCase().trim() == itemName ||
                '${item.itemName} ${v.variantName}'.toLowerCase().trim() ==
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
            matchedVariant = item.defaultVariant;
            break;
          }
        }
      }

      if (matchedItem != null) {
        for (var i = 0; i < qty; i++) {
          notifier.addItem(matchedItem, matchedVariant);
        }
      }
    }
    if (mounted) {
      setState(() => _cartPanelCollapsed = false);
      _collapseLeftNav();
      AppFeedback.success(context, 'AI added ${orders.length} items to order');
    }
  }

  void _dismissSearchFocusOnDrawer(bool isOpen) {
    FocusScope.of(context).unfocus();
    if (!isOpen) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) FocusManager.instance.primaryFocus?.unfocus();
      });
    }
  }

  List<Item> _activeGroups(
    List<Item> items, {
    List<ItemCategory> categories = const [],
  }) {
    final activeCats = sortedCategories(categories.where((c) => c.isActive));
    final orderById = <String, int>{
      for (var i = 0; i < activeCats.length; i++) activeCats[i].id: i,
    };
    final orderByKey = <String, int>{
      for (var i = 0; i < activeCats.length; i++)
        activeCats[i].name.trim().toLowerCase(): i,
    };
    int catOrder(Item g) {
      if (g.categoryId != null && orderById.containsKey(g.categoryId)) {
        return orderById[g.categoryId]!;
      }
      final key = g.sectionLabel?.trim().toLowerCase();
      if (key != null && orderByKey.containsKey(key)) return orderByKey[key]!;
      return 1 << 20;
    }

    final groups = items.where((i) => i.isActive).toList()
      ..sort((a, b) {
        final byCat = catOrder(a).compareTo(catOrder(b));
        if (byCat != 0) return byCat;
        final byOrder = a.displayOrder.compareTo(b.displayOrder);
        return byOrder != 0
            ? byOrder
            : a.itemName.toLowerCase().compareTo(b.itemName.toLowerCase());
      });
    return groups;
  }

  Map<String, Color> _groupCategoryColors(
    List<Item> groups,
    List<ItemCategory> categories,
  ) {
    final byId = {for (final c in categories) c.id: c};
    final byKey = {for (final c in categories) c.name.trim().toLowerCase(): c};
    final out = <String, Color>{};
    for (final g in groups) {
      final cat =
          (g.categoryId != null ? byId[g.categoryId!] : null) ??
          (g.sectionLabel != null
              ? byKey[g.sectionLabel!.trim().toLowerCase()]
              : null);
      final argb = parseMasterHexColor(cat?.color);
      if (argb != null) out[g.id] = Color(argb);
    }
    return out;
  }

  bool _matchesDiet(String foodType) => switch (_dietFilter) {
    PosDietFilter.all => true,
    PosDietFilter.veg => foodType == 'veg',
    PosDietFilter.egg => foodType == 'egg',
    PosDietFilter.nonVeg => foodType == 'non-veg',
  };

  List<PosSellableEntry> _entriesForGroup(
    Item group,
    MenuTimingView timing,
    SessionClosureIndex closures,
  ) {
    final outOfTime = timing.isOutOfTime(group.id);
    final isAllDay = timing.isConfigured && timing.timing.isAllDay(group.id);
    final variants = group.sellableVariants;
    if (variants.isNotEmpty) {
      return [
        for (final v in variants)
          () {
            final closure = closures.closureForItem(group.id, variantId: v.id);
            final closedLabel = closure != null
                ? closures.closedSessionNameFor(group.id, variantId: v.id)
                : null;
            return PosSellableEntry(
              item: group,
              variant: v,
              isOutOfTime: outOfTime,
              isAllDay: isAllDay,
              isSessionClosed: closure != null,
              closedSessionLabel: closedLabel,
              closedReason: closure?.reason,
            );
          }(),
      ];
    }
    if (group.variants.isEmpty) {
      final closure = closures.closureForItem(group.id);
      final closedLabel = closure != null
          ? closures.closedSessionNameFor(group.id)
          : null;
      return [
        PosSellableEntry(
          item: group,
          isOutOfTime: outOfTime,
          isAllDay: isAllDay,
          isSessionClosed: closure != null,
          closedSessionLabel: closedLabel,
          closedReason: closure?.reason,
        ),
      ];
    }
    return const [];
  }

  List<PosSellableEntry> _visibleEntries(
    List<Item> timingGroups,
    List<Item> allGroups,
    MenuTimingView timing,
    SessionClosureIndex closures,
  ) {
    final q = _searchQuery.trim().toLowerCase();
    final searching = q.isNotEmpty;
    final sourceGroups = searching ? allGroups : timingGroups;
    final out = <PosSellableEntry>[];

    for (final g in sourceGroups) {
      if (!searching &&
          _groupView &&
          _selectedGroupId != null &&
          g.id != _selectedGroupId) {
        continue;
      }
      for (final entry in _entriesForGroup(g, timing, closures)) {
        if (!_matchesDiet(entry.foodType)) continue;
        if (searching) {
          final hit =
              entry.displayName.toLowerCase().contains(q) ||
              g.itemName.toLowerCase().contains(q) ||
              g.itemCode.toLowerCase().contains(q);
          if (!hit) continue;
        }
        out.add(entry);
      }
    }
    return out;
  }

  void _collapseLeftNav() {
    if (!mounted) return;
    const CollapseLeftNavNotification().dispatch(context);
  }

  void _showClosedEntryMessage(PosSellableEntry entry) {
    final sess = entry.closedSessionLabel;
    final reason = entry.closedReason;
    final msg = [
      '${entry.displayName} is closed',
      if (sess != null && sess.isNotEmpty) 'for $sess session',
      if (reason != null && reason.isNotEmpty) '($reason)',
    ].join(' ');
    AppFeedback.toastError(context, msg);
  }

  void _addEntry(PosSellableEntry entry) {
    if (entry.isSessionClosed) {
      _showClosedEntryMessage(entry);
      return;
    }
    if (!entry.isAvailable) return;
    ref.read(cartProvider(null).notifier).addItem(entry.item, entry.variant);
    if (_cartPanelCollapsed) {
      setState(() => _cartPanelCollapsed = false);
    }
    _collapseLeftNav();
  }

  /// Position of the match Enter adds, or -1 when nothing is searched. It
  /// starts on the first open match until the arrow keys move it.
  int _highlightIndex(List<PosSellableEntry> visible) {
    final blocked = {
      for (final e in visible)
        if (e.isSessionClosed || !e.isAvailable)
          menuEntryKey(e.item, e.variant),
    };
    _highlight.isClosed = (item, [variant]) =>
        blocked.contains(menuEntryKey(item, variant));
    return _highlight.indexIn(_menuEntries(visible));
  }

  List<MenuEntry> _menuEntries(List<PosSellableEntry> visible) => [
    for (final e in visible) (e.item, e.variant),
  ];

  KeyEventResult _onSearchKey(KeyEvent event, List<PosSellableEntry> visible) {
    if (!_searchFocusNode.hasFocus ||
        !_highlight.handleKey(event, _menuEntries(visible))) {
      return KeyEventResult.ignored;
    }
    setState(() {});
    return KeyEventResult.handled;
  }

  /// Enter adds the highlighted match and selects the text, so the next item
  /// can be typed over it (Enter again adds one more).
  void _addHighlighted(List<PosSellableEntry> visible) {
    final index = _highlightIndex(visible);
    if (index < 0) return;
    final entry = visible[index];
    if (entry.isAvailable || entry.isSessionClosed) {
      _addEntry(entry);
    } else {
      _showClosedEntryMessage(entry);
    }
    _searchFocusNode.requestFocus();
    _searchController.selection = TextSelection(
      baseOffset: 0,
      extentOffset: _searchController.text.length,
    );
  }

  void _clearAllFilters() {
    _searchController.clear();
    setState(() {
      _searchQuery = '';
      _selectedGroupId = null;
      _dietFilter = PosDietFilter.all;
    });
    ref.read(menuTimingPickProvider.notifier).pick(kAllMenuSessionsPick);
  }

  void _focusSearch() {
    _searchFocusNode.requestFocus();
    _searchController.selection = TextSelection(
      baseOffset: 0,
      extentOffset: _searchController.text.length,
    );
  }

  void _handleEscape() {
    if (_showFilters) {
      setState(() => _showFilters = false);
      return;
    }
    if (_searchQuery.isNotEmpty) {
      _searchController.clear();
      setState(() => _searchQuery = '');
      _terminalFocusNode.requestFocus();
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final size = MediaQuery.sizeOf(context);
    final isTablet = size.width > 800;
    final cart = ref.watch(cartProvider(null));
    final authState = ref.watch(authStateProvider);
    final user = authState.value;

    if (user == null) return const SizedBox.shrink();

    ref.listen<List<CartItem>>(cartProvider(null), (prev, next) {
      if (next.isEmpty && _cartPanelCollapsed && !_pinDrawer) {
        setState(() => _cartPanelCollapsed = false);
      }
      if ((prev == null || prev.isEmpty) &&
          next.isNotEmpty &&
          !_cartPanelCollapsed) {
        _collapseLeftNav();
      }
    });

    final itemGroupsAsync = ref.watch(itemGroupsProvider(user.companyId));
    final company = ref.watch(companyProvider(user.companyId)).value;
    final settings =
        ref.watch(companySettingsProvider(user.companyId)).value ??
        CompanySettings.defaultsFor(
          user.companyId,
          companyCode: company?.companyCode,
          hasGst: company?.hasGst ?? true,
        );
    final tables = ref.watch(tablesProvider(user.companyId)).value ?? const [];
    final access = ref.watch(currentAccessProvider);
    final canDiscount = _canDiscountFor(access, settings);
    final companyImages = company?.showItemImages ?? true;
    final gridDensity = ref.watch(posGridDensityProvider);
    final effectiveDensity = companyImages
        ? gridDensity
        : PosGridDensity.textOnly;
    final heldOrders = ref.watch(heldOrdersProvider);
    final tokenNumber = ref.watch(quickOrderTokenProvider);
    final timing = watchMenuTiming(ref, user.companyId);
    final closures = watchSessionClosures(ref, user.companyId);
    final closedItemIds = {
      for (final ci in cart)
        if (!ci.isBuffet &&
            closures.isItemClosed(ci.item.id, variantId: ci.variant?.id))
          '${ci.item.id}|${ci.variant?.id ?? ''}',
    };
    final buffetEnabled = company?.hasBuffetMaster ?? false;
    final buffetSessions = buffetEnabled
        ? (ref.watch(buffetSessionsProvider(user.companyId)).value ??
              const <BuffetSession>[])
        : const <BuffetSession>[];

    final freeTables = tables.where((t) => t.isFree).toList();
    final resolvedTable = _resolveTable(freeTables);
    final totals = computePosTotals(
      cart: cart,
      settings: settings,
      discountKind: _discountKind,
      discountValue: _discountValue,
      allowDiscount: canDiscount && _orderType != PosOrderType.quick,
      packingEnabled: _packingEnabled,
      serviceEnabled: _serviceEnabled,
    );

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.slash): _focusSearch,
        const SingleActivator(LogicalKeyboardKey.escape): _handleEscape,
      },
      child: Focus(
        focusNode: _terminalFocusNode,
        autofocus: true,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final desktopCart = constraints.maxWidth >= 980;
            final masterCategories =
                ref.watch(itemCategoriesProvider(user.companyId)).value ??
                const <ItemCategory>[];
            final sourceItems = itemGroupsAsync.value;
            final List<Item> allGroups;
            if (sourceItems == null) {
              allGroups = const <Item>[];
            } else if (identical(sourceItems, _cachedSourceItems) &&
                identical(masterCategories, _cachedCategories)) {
              allGroups = _cachedAllGroups!;
            } else {
              _cachedSourceItems = sourceItems;
              _cachedCategories = masterCategories;
              allGroups = _cachedAllGroups = _activeGroups(
                sourceItems,
                categories: masterCategories,
              );
              _cachedAllGroupColors = _groupCategoryColors(
                allGroups,
                masterCategories,
              );
              _cachedFilterKey = null;
            }

            final activeTimingIds = timing.isConfigured
                ? timing.timing.activeAt(timing.now).map((s) => s.id).join(',')
                : '';
            final closedSig = [
              for (final c in closures.closures)
                if (c.isClosed)
                  '${c.itemId}:${c.menuSessionId}:${c.businessDate}',
            ].join(',');
            final filterKey =
                '${_searchQuery.trim()}|$_groupView|$_selectedGroupId|$_dietFilter|'
                '${timing.isConfigured}|${timing.isShowingAll}|${timing.pickedSessionId}|$activeTimingIds|$closedSig';
            final List<Item> timingGroups;
            final Map<String, Color> groupColors;
            final List<PosSellableEntry> visibleEntries;
            final Map<String, int> groupCounts;
            final int totalDietCount;

            if (sourceItems != null && _cachedFilterKey == filterKey) {
              timingGroups = _cachedTimingGroups!;
              groupColors = _cachedTimingGroupColors!;
              visibleEntries = _cachedVisibleEntries!;
              groupCounts = _cachedGroupCounts!;
              totalDietCount = _cachedTotalDietCount;
            } else {
              timingGroups = (timing.isConfigured && _searchQuery.isEmpty)
                  ? allGroups.where((g) => timing.showsInGrid(g.id)).toList()
                  : allGroups;
              final allColors =
                  _cachedAllGroupColors ?? const <String, Color>{};
              groupColors = {
                for (final g in timingGroups)
                  if (allColors.containsKey(g.id)) g.id: allColors[g.id]!,
              };
              visibleEntries = _visibleEntries(
                timingGroups,
                allGroups,
                timing,
                closures,
              );
              final counts = <String, int>{};
              var dietTotal = 0;
              for (final g in timingGroups) {
                final count = _entriesForGroup(
                  g,
                  timing,
                  closures,
                ).where((e) => _matchesDiet(e.foodType)).length;
                counts[g.id] = count;
                dietTotal += count;
              }
              groupCounts = counts;
              totalDietCount = dietTotal;
              if (sourceItems != null) {
                _cachedFilterKey = filterKey;
                _cachedTimingGroups = timingGroups;
                _cachedTimingGroupColors = groupColors;
                _cachedVisibleEntries = visibleEntries;
                _cachedGroupCounts = groupCounts;
                _cachedTotalDietCount = totalDietCount;
              }
            }

            return Scaffold(
              key: _scaffoldKey,
              onDrawerChanged: _dismissSearchFocusOnDrawer,
              onEndDrawerChanged: _dismissSearchFocusOnDrawer,
              endDrawer: desktopCart
                  ? null
                  : Drawer(
                      width: isTablet ? 376 : size.width * 0.94,
                      shape: const RoundedRectangleBorder(
                        borderRadius: BorderRadius.horizontal(
                          left: Radius.circular(22),
                        ),
                      ),
                      child: _buildOrderDrawer(
                        cart: cart,
                        totals: totals,
                        settings: settings,
                        timing: timing,
                        freeTables: freeTables,
                        resolvedTable: resolvedTable,
                        tokenNumber: tokenNumber,
                        canDiscount: canDiscount,
                        user: user,
                        companyName: company?.companyName ?? 'Rasabhojan',
                        closedItemIds: closedItemIds,
                        onCollapse: () => Navigator.of(context).maybePop(),
                      ),
                    ),
              body: _buildBody(
                desktopCart: desktopCart,
                menu: _buildMenuArea(
                  isDark: isDark,
                  user: user,
                  companyName: company?.companyName ?? 'Rasabhojan',
                  companyImages: companyImages,
                  effectiveDensity: effectiveDensity,
                  itemGroupsAsync: itemGroupsAsync,
                  allGroups: allGroups,
                  timingGroups: timingGroups,
                  groupColors: groupColors,
                  groupCounts: groupCounts,
                  totalDietCount: totalDietCount,
                  visibleEntries: visibleEntries,
                  timing: timing,
                  closures: closures,
                  canManageClosures: access.can('pos.itemClose'),
                  settings: settings,
                  buffetEnabled: buffetEnabled,
                  buffetSessions: buffetSessions,
                  cart: cart,
                  totals: totals,
                  heldOrders: heldOrders,
                  isTablet: isTablet,
                  desktopCart: desktopCart,
                ),
                cart: cart,
                totals: totals,
                settings: settings,
                timing: timing,
                freeTables: freeTables,
                resolvedTable: resolvedTable,
                tokenNumber: tokenNumber,
                canDiscount: canDiscount,
                isDark: isDark,
                user: user,
                companyName: company?.companyName ?? 'Rasabhojan',
                closedItemIds: closedItemIds,
              ),
              bottomSheet: !isTablet && !desktopCart && cart.isNotEmpty
                  ? _buildMobileOrderPanel(
                      cart,
                      totals,
                      resolvedTable,
                      isDark,
                      user,
                      settings,
                      timing,
                      canDiscount,
                      company?.companyName ?? 'Rasabhojan',
                    )
                  : null,
            );
          },
        ),
      ),
    );
  }

  Widget _buildMenuArea({
    required bool isDark,
    required UserProfile user,
    required String companyName,
    required bool companyImages,
    required PosGridDensity effectiveDensity,
    required AsyncValue<List<Item>> itemGroupsAsync,
    required List<Item> allGroups,
    required List<Item> timingGroups,
    required Map<String, Color> groupColors,
    required Map<String, int> groupCounts,
    required int totalDietCount,
    required List<PosSellableEntry> visibleEntries,
    required MenuTimingView timing,
    required SessionClosureIndex closures,
    required bool canManageClosures,
    required CompanySettings settings,
    required bool buffetEnabled,
    required List<BuffetSession> buffetSessions,
    required List<CartItem> cart,
    required PosTotals totals,
    required List<HeldPosOrder> heldOrders,
    required bool isTablet,
    required bool desktopCart,
  }) {
    // Reset selected group if switching timing hid it
    if (_selectedGroupId != null &&
        !timingGroups.any((g) => g.id == _selectedGroupId)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() => _selectedGroupId = null);
      });
    }

    final isCompactMobile = context.isCompactWindow;

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: () {
        _terminalFocusNode.requestFocus();
        if (_showFilters) setState(() => _showFilters = false);
      },
      child: Stack(
        children: [
          SafeArea(
            bottom: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PosTopBar(
                  companyId: user.companyId,
                  storeName: companyName,
                  isDark: isDark,
                  timing: timing,
                  heldCount: heldOrders.length,
                  groupView: _groupView,
                  showFilterPopover: _showFilters,
                  hasActiveControls:
                      timing.pickedSessionId != null ||
                      !_groupView ||
                      _dietFilter != PosDietFilter.all,
                  cartCount: totals.itemCount,
                  cartTotal: totals.total,
                  onOpenNav: context.isWideWindow
                      ? null
                      : () => Scaffold.maybeOf(context)?.openDrawer(),
                  onOpenHeldOrders: () => _showHeldOrdersDialog(isDark),
                  onToggleGroupView: () =>
                      setState(() => _groupView = !_groupView),
                  onToggleFilters: () {
                    if (isCompactMobile) {
                      _showMobileControlsSheet(
                        companyId: user.companyId,
                        timing: timing,
                        companyAllowsImages: companyImages,
                      );
                    } else {
                      setState(() => _showFilters = !_showFilters);
                    }
                  },
                  onToggleDrawer: () {
                    if (desktopCart) {
                      final opening = cart.isEmpty
                          ? !_pinDrawer
                          : _cartPanelCollapsed;
                      setState(() {
                        if (cart.isEmpty) {
                          _pinDrawer = !_pinDrawer;
                          _cartPanelCollapsed = false;
                        } else {
                          _cartPanelCollapsed = !_cartPanelCollapsed;
                        }
                      });
                      if (opening) _collapseLeftNav();
                    } else {
                      _collapseLeftNav();
                      _scaffoldKey.currentState?.openEndDrawer();
                    }
                  },
                ),
                // Arrow keys in the search box choose the match Enter adds.
                Focus(
                  canRequestFocus: false,
                  skipTraversal: true,
                  onKeyEvent: (_, event) => _onSearchKey(event, visibleEntries),
                  child: PosMenuToolbar(
                    isDark: isDark,
                    groupView: _groupView,
                    groups: timingGroups,
                    selectedGroupId: _selectedGroupId,
                    groupItemCounts: groupCounts,
                    groupColors: groupColors,
                    totalItemCount: totalDietCount,
                    timing: timing,
                    searchController: _searchController,
                    searchFocusNode: _searchFocusNode,
                    searchQuery: _searchQuery,
                    dietFilter: _dietFilter,
                    isVoiceEnabled: _isVoiceAIEnabled,
                    isListening: _isListening,
                    onSelectGroup: (gid) =>
                        setState(() => _selectedGroupId = gid),
                    onSearchChanged: (v) => setState(() {
                      _searchQuery = v.toLowerCase();
                      _highlight.reset();
                    }),
                    onSearchSubmitted: () => _addHighlighted(visibleEntries),
                    onClearSearch: () {
                      _searchController.clear();
                      setState(() => _searchQuery = '');
                      _terminalFocusNode.requestFocus();
                    },
                    onToggleMic: _isListening
                        ? _stopListening
                        : _startListening,
                    onSelectDiet: (d) => setState(() => _dietFilter = d),
                  ),
                ),
                if (!isCompactMobile || _searchQuery.trim().isNotEmpty)
                  _buildGridMetaBar(
                    isDark,
                    timing,
                    visibleEntries.length,
                    closures: closures,
                    canManageClosures: canManageClosures,
                    companyId: user.companyId,
                  ),
                Expanded(
                  child: itemGroupsAsync.when(
                    data: (_) => visibleEntries.isEmpty
                        ? _buildEmptyState(
                            isDark,
                            timing,
                            hasFilters:
                                _searchQuery.isNotEmpty ||
                                _dietFilter != PosDietFilter.all ||
                                _selectedGroupId != null ||
                                (timing.isConfigured && !timing.isShowingAll),
                          )
                        : _buildEntriesGrid(
                            visibleEntries,
                            cart,
                            effectiveDensity,
                          ),
                    loading: () => _buildSkeletonGrid(isDark),
                    error: (e, _) => _buildNetworkErrorState(e, isDark, user),
                  ),
                ),
              ],
            ),
          ),
          if (_isVoiceAIEnabled)
            Positioned(
              right: 18,
              bottom: 18,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_isProcessingAI)
                    const Padding(
                      padding: EdgeInsets.only(bottom: 10),
                      child: CircularProgressIndicator(
                        color: AppColors.primaryAmber,
                      ),
                    )
                  else if (_isListening)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      margin: const EdgeInsets.only(bottom: 8),
                      decoration: BoxDecoration(
                        color: AppColors.error.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Text(
                        'Listening…',
                        style: GoogleFonts.inter(
                          color: AppColors.error,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  FloatingActionButton.small(
                    onPressed: _isListening ? _stopListening : _startListening,
                    backgroundColor: _isListening
                        ? AppColors.error
                        : AppColors.primaryOrange,
                    child: Icon(
                      _isListening ? Icons.stop : Icons.mic,
                      color: Colors.white,
                    ),
                  ),
                ],
              ),
            ),
          if (_showFilters)
            Positioned(
              top: 62,
              right: 16,
              child: PosQuickControlsPopover(
                isDark: isDark,
                voiceAiEnabled: _isVoiceAIEnabled,
                gridDensity: effectiveDensity,
                pinDrawer: _pinDrawer,
                companyAllowsImages: companyImages,
                onToggleVoiceAi: (v) => setState(() => _isVoiceAIEnabled = v),
                onSelectDensity: (d) =>
                    ref.read(posGridDensityProvider.notifier).setDensity(d),
                onTogglePinDrawer: (v) {
                  setState(() {
                    _pinDrawer = v;
                    if (v) _cartPanelCollapsed = false;
                  });
                  if (v) _collapseLeftNav();
                },
                onToggleDark: () =>
                    ref.read(isDarkModeProvider.notifier).toggle(),
                onClose: () => setState(() => _showFilters = false),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildGridMetaBar(
    bool isDark,
    MenuTimingView timing,
    int count, {
    required SessionClosureIndex closures,
    required bool canManageClosures,
    required String companyId,
  }) {
    final muted = isDark ? AppColors.textWhiteMuted : AppColors.textDarkMuted;
    final active = timing.isConfigured
        ? timing.timing.activeAt(timing.now)
        : const <MenuSession>[];
    final pickedSession = timing.pickedSessionId == null
        ? null
        : timing.timing.sessions
              .where((s) => s.id == timing.pickedSessionId)
              .firstOrNull;
    final closedCount = closures.targetSessions().fold<int>(
      0,
      (sum, s) => sum + closures.activeClosuresForSession(s).length,
    );

    final String label;
    if (_searchQuery.trim().isNotEmpty) {
      label = 'Search: "${_searchQuery.trim()}" · Arrows choose, Enter adds';
    } else if (!timing.isConfigured || timing.isShowingAll) {
      label = 'Showing Full Menu';
    } else if (pickedSession != null) {
      label =
          'Showing ${pickedSession.name} (${formatTimeOfDay12h(pickedSession.startMinute)}–${formatTimeOfDay12h(pickedSession.endMinute)}) + All-Day';
    } else if (active.isNotEmpty) {
      final s = active.first;
      label =
          'Showing ${s.name} (${formatTimeOfDay12h(s.startMinute)}–${formatTimeOfDay12h(s.endMinute)}) + All-Day';
    } else {
      label = 'Off-peak hours · Showing All-Day items';
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 2),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.inter(
                fontSize: 11.5,
                fontWeight: FontWeight.w500,
                color: muted,
              ),
            ),
          ),
          if (timing.isConfigured &&
              (closedCount > 0 || canManageClosures)) ...[
            const SizedBox(width: 8),
            InkWell(
              onTap: canManageClosures
                  ? () => SessionItemClosurePane.showModal(
                      context,
                      companyId: companyId,
                      permissionKey: 'pos.itemClose',
                      initialSessionId:
                          pickedSession?.id ?? active.firstOrNull?.id,
                    )
                  : null,
              borderRadius: BorderRadius.circular(999),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: closedCount > 0
                      ? AppColors.error.withValues(alpha: 0.12)
                      : (isDark
                            ? AppColors.darkElevated
                            : const Color(0xFFF2EEE8)),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: closedCount > 0
                        ? AppColors.error.withValues(alpha: 0.4)
                        : (isDark
                              ? AppColors.darkBorder
                              : const Color(0xFFE5DDD2)),
                  ),
                ),
                child: Text(
                  closedCount > 0
                      ? '⛔ $closedCount Closed${canManageClosures ? ' · Manage' : ''}'
                      : 'Session Close',
                  style: GoogleFonts.inter(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: closedCount > 0 ? AppColors.error : muted,
                  ),
                ),
              ),
            ),
          ],
          const SizedBox(width: 8),
          Text(
            '$count item${count == 1 ? '' : 's'}',
            style: GoogleFonts.jetBrainsMono(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: muted,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEntriesGrid(
    List<PosSellableEntry> entries,
    List<CartItem> cart,
    PosGridDensity density,
  ) {
    final highlighted = _highlightIndex(entries);
    final cartQtyByKey = <String, int>{};
    for (final ci in cart) {
      final key = '${ci.item.id}:${ci.variant?.id ?? 'default'}';
      cartQtyByKey[key] = (cartQtyByKey[key] ?? 0) + ci.qty;
    }
    final delegate = switch (density) {
      PosGridDensity.photo => const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 175,
        mainAxisExtent: 162,
        crossAxisSpacing: 10,
        mainAxisSpacing: 10,
      ),
      PosGridDensity.densePhoto =>
        const SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 145,
          mainAxisExtent: 138,
          crossAxisSpacing: 8,
          mainAxisSpacing: 8,
        ),
      PosGridDensity.textOnly => const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 230,
        mainAxisExtent: 68,
        crossAxisSpacing: 8,
        mainAxisSpacing: 8,
      ),
    };

    final padding = _gridPadding(cart);

    return LayoutBuilder(
      builder: (context, box) {
        // The column count the delegate lays out.
        _highlight.setGrid(
          columns:
              ((box.maxWidth - padding.horizontal) /
                      (delegate.maxCrossAxisExtent + delegate.crossAxisSpacing))
                  .ceil()
                  .clamp(1, 100),
          tileHeight: delegate.mainAxisExtent ?? 0,
          spacing: delegate.mainAxisSpacing,
          topPadding: padding.top,
        );
        return GridView.builder(
          controller: _highlight.scroll,
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          scrollCacheExtent: const ScrollCacheExtent.pixels(600),
          padding: padding,
          gridDelegate: delegate,
          itemCount: entries.length,
          itemBuilder: (context, index) {
            final entry = entries[index];
            final qty = cartQtyByKey[entry.key] ?? 0;
            final isEnterTarget = index == highlighted;

            if (density == PosGridDensity.textOnly) {
              return CompactVariantTile(
                key: ValueKey(entry.key),
                name: entry.displayName,
                price: entry.rate,
                foodType: entry.foodType,
                cartCount: qty,
                isAvailable: entry.isAvailable,
                isSessionClosed: entry.isSessionClosed,
                closedSessionLabel: entry.closedSessionLabel,
                isOutOfTime: entry.isOutOfTime,
                isEnterTarget: isEnterTarget,
                onTap: () => _addEntry(entry),
                onClosedTap: () => _showClosedEntryMessage(entry),
              );
            }

            return SimpleVariantTile(
              key: ValueKey(entry.key),
              name: entry.displayName,
              price: entry.rate,
              foodType: entry.foodType,
              imageUrl: entry.imageUrl,
              cartCount: qty,
              isAvailable: entry.isAvailable,
              isSessionClosed: entry.isSessionClosed,
              closedSessionLabel: entry.closedSessionLabel,
              isOutOfTime: entry.isOutOfTime,
              showAllDayTag: entry.isAllDay && !entry.isOutOfTime,
              isEnterTarget: isEnterTarget,
              dense: density == PosGridDensity.densePhoto,
              onTap: () => _addEntry(entry),
              onClosedTap: () => _showClosedEntryMessage(entry),
              onRemove: () => ref
                  .read(cartProvider(null).notifier)
                  .decrementQty(entry.item.id, entry.variant?.id),
            );
          },
        );
      },
    );
  }

  EdgeInsets _gridPadding(List<CartItem> cart) {
    final mq = MediaQuery.of(context);
    final isTablet = mq.size.width > 800;
    final needsClearance = !isTablet && cart.isNotEmpty;
    final bottom = needsClearance ? 96.0 + mq.viewPadding.bottom : 18.0;
    return EdgeInsets.fromLTRB(14, 8, 14, bottom);
  }

  Widget _buildBody({
    required bool desktopCart,
    required Widget menu,
    required List<CartItem> cart,
    required PosTotals totals,
    required CompanySettings settings,
    required MenuTimingView timing,
    required List<CafeTable> freeTables,
    required CafeTable? resolvedTable,
    required int tokenNumber,
    required bool canDiscount,
    required bool isDark,
    required UserProfile user,
    required String companyName,
    required Set<String> closedItemIds,
  }) {
    if (!desktopCart) return menu;
    final visible = (cart.isNotEmpty || _pinDrawer) && !_cartPanelCollapsed;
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
          child: IgnorePointer(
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
                child: Container(
                  decoration: BoxDecoration(
                    color: isDark
                        ? AppColors.darkSurface
                        : AppColors.lightSurface,
                    border: Border(
                      left: BorderSide(
                        color: isDark
                            ? AppColors.darkBorder
                            : AppColors.lightBorder,
                      ),
                    ),
                    boxShadow: visible
                        ? [
                            BoxShadow(
                              color: Colors.black.withValues(
                                alpha: isDark ? 0.35 : 0.10,
                              ),
                              blurRadius: 30,
                              spreadRadius: -10,
                              offset: const Offset(-10, 0),
                            ),
                          ]
                        : null,
                  ),
                  child: ClipRect(
                    child: _buildOrderDrawer(
                      cart: cart,
                      totals: totals,
                      settings: settings,
                      timing: timing,
                      freeTables: freeTables,
                      resolvedTable: resolvedTable,
                      tokenNumber: tokenNumber,
                      canDiscount: canDiscount,
                      user: user,
                      companyName: companyName,
                      closedItemIds: closedItemIds,
                      onCollapse: () => setState(() {
                        _cartPanelCollapsed = true;
                        _pinDrawer = false;
                      }),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        _buildCartExpandHandle(cart, totals, isDark),
      ],
    );
  }

  Widget _buildCartExpandHandle(
    List<CartItem> cart,
    PosTotals totals,
    bool isDark,
  ) {
    final show = cart.isNotEmpty && _cartPanelCollapsed && !_cartPanelReserved;
    final accent = isDark ? AppColors.primaryAmber : AppColors.primaryOrange;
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
                onTap: () {
                  setState(() => _cartPanelCollapsed = false);
                  _collapseLeftNav();
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 12,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.chevron_left_rounded,
                        color: Colors.white,
                      ),
                      const SizedBox(height: 5),
                      const Icon(
                        Icons.receipt_long_rounded,
                        color: Colors.white,
                        size: 19,
                      ),
                      const SizedBox(height: 5),
                      Text(
                        '${totals.itemCount}',
                        style: GoogleFonts.inter(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                          fontSize: 13,
                        ),
                      ),
                      MoneyText(
                        '₹${totals.total.toStringAsFixed(0)}',
                        style: GoogleFonts.jetBrainsMono(
                          color: Colors.white.withValues(alpha: 0.9),
                          fontWeight: FontWeight.w700,
                          fontSize: 10.5,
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

  Widget _buildOrderDrawer({
    required List<CartItem> cart,
    required PosTotals totals,
    required CompanySettings settings,
    required MenuTimingView timing,
    required List<CafeTable> freeTables,
    required CafeTable? resolvedTable,
    required int tokenNumber,
    required bool canDiscount,
    required UserProfile user,
    required String companyName,
    required Set<String> closedItemIds,
    VoidCallback? onCollapse,
  }) {
    final notifier = ref.read(cartProvider(null).notifier);
    return PosOrderDrawer(
      cart: cart,
      totals: totals,
      settings: settings,
      timing: timing,
      freeTables: freeTables,
      closedItemIds: closedItemIds,
      tokenNumber: tokenNumber,
      orderType: _orderType,
      selectedTable: resolvedTable,
      pax: _pax,
      customerName: _customerName,
      orderNote: _orderNote,
      canDiscount: canDiscount,
      discountApproved: _discountApproved,
      discountKind: _discountKind,
      discountValue: _discountValue,
      autoPrintBill: _autoPrintBill,
      autoPrintKot: _autoPrintKot,
      packingEnabled: _packingEnabled,
      serviceEnabled: _serviceEnabled,
      showGstAndCash: _showGstAndCash,
      processingPayment: _processingPayment,
      onCollapse: onCollapse,
      onOrderTypeChanged: (type) {
        setState(() {
          _orderType = type;
          if (type == PosOrderType.takeaway) {
            _packingEnabled = true;
          } else if (type == PosOrderType.quick) {
            _packingEnabled = false;
            _discountValue = 0;
            _discountApproved = false;
          }
        });
      },
      onTableSelected: (t) => setState(() => _selectedTable = t),
      onPaxChanged: (p) => setState(() => _pax = p),
      onCustomerChanged: (v) => _customerName = v,
      onOrderNoteChanged: (v) => _orderNote = v,
      onClearCart: () {
        notifier.clear();
        setState(() {
          _discountValue = 0;
          _discountApproved = false;
          _customerName = '';
          _orderNote = '';
        });
      },
      onIncrementItem: (ci) =>
          notifier.incrementQty(ci.item.id, ci.variant?.id),
      onDecrementItem: (ci) =>
          notifier.decrementQty(ci.item.id, ci.variant?.id),
      onRemoveItem: (ci) => notifier.removeItem(ci.item.id, ci.variant?.id),
      onEditItemNote: (ci) => _showItemNoteDialog(ci),
      onClearItemNote: (ci) =>
          notifier.updateNotes(ci.item.id, null, ci.variant?.id),
      onToggleAutoPrintBill: (v) => setState(() => _autoPrintBill = v),
      onToggleAutoPrintKot: (v) => setState(() => _autoPrintKot = v),
      onTogglePacking: (v) => setState(() => _packingEnabled = v),
      onToggleService: (v) => setState(() => _serviceEnabled = v),
      onToggleGstAndCash: (v) => setState(() => _showGstAndCash = v),
      onSetDiscount: (kind, val) => setState(() {
        _discountKind = kind;
        _discountValue = val;
        _discountApproved = false;
      }),
      onRequestDiscountApproval: () async {
        final ok = await ensureAccess(context, 'pos.discount');
        if (ok && mounted) setState(() => _discountApproved = true);
        return ok;
      },
      onPrintPreBill: () => _openSlipDialog(
        title: 'Provisional Pre-Bill',
        message: 'Check bill preview before payment.',
        cart: cart,
        totals: totals,
        settings: settings,
        paymentMode: 'UNPAID',
        table: resolvedTable,
        tokenNumber: tokenNumber,
      ),
      onPreviewSlip: () => _openSlipDialog(
        title: 'Receipt Preview',
        message: '80mm thermal slip preview.',
        cart: cart,
        totals: totals,
        settings: settings,
        paymentMode: 'PREVIEW',
        table: resolvedTable,
        tokenNumber: tokenNumber,
      ),
      onHoldOrder: () => _holdCurrentOrder(cart, resolvedTable),
      onPay: (mode, cashTendered) => _completeBill(
        paymentMode: mode,
        cashTendered: cashTendered,
        cart: cart,
        totals: totals,
        settings: settings,
        user: user,
        companyName: companyName,
        table: resolvedTable,
        tokenNumber: tokenNumber,
        canDiscount: canDiscount,
      ),
      onSendDineInKot: () => _sendDineInKot(cart, user, resolvedTable),
    );
  }

  Future<void> _showItemNoteDialog(CartItem ci) async {
    final ctrl = TextEditingController(text: ci.notes ?? '');
    const presets = [
      'Less sugar',
      'Extra hot',
      'No onion/garlic',
      'Extra crispy',
      'Parcel separate',
    ];
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Kitchen Note · ${ci.itemName}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final p in presets)
                  ActionChip(
                    label: Text(p, style: const TextStyle(fontSize: 11.5)),
                    onPressed: () => ctrl.text = p,
                  ),
              ],
            ),
            const SizedBox(height: 10),
            TextField(
              controller: ctrl,
              autofocus: true,
              textCapitalization: TextCapitalization.sentences,
              inputFormatters: const [FirstLetterCapsFormatter()],
              decoration: const InputDecoration(
                hintText: 'Type kitchen instruction…',
                border: OutlineInputBorder(),
                isDense: true,
              ),
              onSubmitted: (v) => Navigator.pop(ctx, v),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text),
            child: const Text('Save Note'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (result != null && mounted) {
      ref
          .read(cartProvider(null).notifier)
          .updateNotes(ci.item.id, result, ci.variant?.id);
    }
  }

  void _holdCurrentOrder(List<CartItem> cart, CafeTable? table) {
    if (cart.isEmpty) return;
    final token = ref.read(quickOrderTokenProvider.notifier).consumeNext();
    ref
        .read(heldOrdersProvider.notifier)
        .add(
          HeldPosOrder(
            id: 'H-$token',
            tokenNumber: token,
            orderType: _orderType,
            customerName: _customerName.trim(),
            orderNote: _orderNote.trim(),
            tableId: table?.id,
            pax: _pax,
            packingEnabled: _packingEnabled,
            serviceEnabled: _serviceEnabled,
            items: [for (final ci in cart) ci.copyWith()],
            heldAt: DateTime.now(),
          ),
        );
    ref.read(cartProvider(null).notifier).clear();
    setState(() {
      _customerName = '';
      _orderNote = '';
      _discountValue = 0;
      _discountApproved = false;
    });
    if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    }
    AppFeedback.success(context, 'Order #Q-$token parked in Held Orders');
  }

  Future<void> _showHeldOrdersDialog(bool isDark) async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => Consumer(
        builder: (ctx, ref, _) {
          final held = ref.watch(heldOrdersProvider);
          final tables =
              ref
                  .watch(
                    tablesProvider(
                      ref.read(authStateProvider).value?.companyId ?? '',
                    ),
                  )
                  .value ??
              const <CafeTable>[];
          return AlertDialog(
            title: Text('Held Quick Orders (${held.length})'),
            content: SizedBox(
              width: 380,
              child: held.isEmpty
                  ? const Padding(
                      padding: EdgeInsets.symmetric(vertical: 20),
                      child: Text(
                        'No held orders right now.',
                        textAlign: TextAlign.center,
                      ),
                    )
                  : ListView.separated(
                      shrinkWrap: true,
                      itemCount: held.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (_, i) {
                        final h = held[i];
                        final itemQty = h.items.fold<int>(
                          0,
                          (s, ci) => s + ci.qty,
                        );
                        return Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: isDark
                                ? AppColors.darkElevated
                                : const Color(0xFFF2EEE8),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      h.displayTitle,
                                      style: GoogleFonts.inter(
                                        fontWeight: FontWeight.w700,
                                        fontSize: 13,
                                      ),
                                    ),
                                    MoneyText(
                                      '$itemQty items · ₹${h.rawSubtotal.toStringAsFixed(0)}',
                                      style: GoogleFonts.inter(fontSize: 11.5),
                                    ),
                                  ],
                                ),
                              ),
                              FilledButton(
                                onPressed: () {
                                  ref
                                      .read(cartProvider(null).notifier)
                                      .replaceAll(h.items);
                                  ref
                                      .read(heldOrdersProvider.notifier)
                                      .remove(h.id);
                                  setState(() {
                                    _orderType = h.orderType;
                                    _customerName = h.customerName;
                                    _orderNote = h.orderNote;
                                    _pax = h.pax;
                                    _packingEnabled = h.packingEnabled;
                                    _serviceEnabled = h.serviceEnabled;
                                    _cartPanelCollapsed = false;
                                    if (h.tableId != null) {
                                      _selectedTable = tables
                                          .where((t) => t.id == h.tableId)
                                          .firstOrNull;
                                    }
                                  });
                                  _collapseLeftNav();
                                  Navigator.pop(ctx);
                                },
                                child: const Text('Resume'),
                              ),
                              IconButton(
                                onPressed: () => ref
                                    .read(heldOrdersProvider.notifier)
                                    .remove(h.id),
                                icon: const Icon(Icons.close_rounded, size: 18),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Close'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _sendDineInKot(
    List<CartItem> cart,
    UserProfile user,
    CafeTable? table,
  ) async {
    if (table == null) {
      AppFeedback.warn(
        context,
        'Select a free table, or use Quick Bill / Takeaway.',
      );
      return;
    }
    if (!await ensureAccess(context, 'tab.kot') || !mounted) return;
    if (_processingPayment.value != null) return;
    _processingPayment.value = 'KOT';

    try {
      final result = await safeApiCall(
        () => Backend.saveOrderWithKot(
          companyId: user.companyId,
          tableId: table.id,
          openedBy: user.id,
          cart: cart,
          waiterId: user.id,
          waiterName: user.fullName,
          enteredBy: user.id,
          pax: _pax,
          tableName: table.tableNumber,
        ),
        timeout: const Duration(seconds: 25),
      );

      if (_autoPrintKot && result.kotNumber != null && mounted) {
        final coordinator = ref.read(printCoordinatorProvider(user.companyId));
        await coordinator.printKot(
          KotPrintRequest(
            kotNumber: result.kotNumber!,
            time: DateTime.now(),
            tableLabel: table.tableNumber,
            waiterName: user.fullName,
            items: [
              for (final ci in cart)
                KotPrintItem(
                  name: ci.itemName,
                  kitchenName: ci.variant?.kitchenName ?? ci.item.kitchenName,
                  qty: ci.qty,
                  notes: ci.notes,
                  categoryKey: categoryRouteKey(ci.item.sectionLabel),
                ),
            ],
          ),
        );
      }

      ref.read(cartProvider(null).notifier).clear();
      ref.invalidate(tablesProvider(user.companyId));
      ref.invalidate(activeKotsProvider(user.companyId));

      if (mounted) {
        // This table is occupied now; let the next order pick a free one.
        setState(() => _selectedTable = null);
        final nav = Navigator.of(context);
        if (nav.canPop()) nav.pop();
        AppFeedback.success(
          context,
          'KOT ${result.kotNumber ?? ''} sent to ${table.tableNumber}',
        );
      }
    } catch (e) {
      if (mounted) AppFeedback.toastError(context, e);
    } finally {
      if (mounted) _processingPayment.value = null;
    }
  }

  Future<void> _completeBill({
    required String paymentMode,
    required double? cashTendered,
    required List<CartItem> cart,
    required PosTotals totals,
    required CompanySettings settings,
    required UserProfile user,
    required String companyName,
    required CafeTable? table,
    required int tokenNumber,
    required bool canDiscount,
  }) async {
    if (!await ensureAccess(context, 'pos.bill') || !mounted) return;
    if (totals.discountAmount > 0 && canDiscount) {
      final overLimit =
          totals.effectiveDiscountPercent > settings.maxDiscountPercent + 0.01;
      final needsApproval =
          (overLimit && settings.managerApproval.discountOverMax) ||
          ref.read(currentAccessProvider).level('pos.discount') ==
              AccessLevel.ask;
      if (needsApproval && !_discountApproved) {
        if (!await ensureAccess(context, 'pos.discount') || !mounted) return;
        _discountApproved = true;
      }
    }
    if (paymentMode == 'CASH' &&
        cashTendered != null &&
        cashTendered + 0.001 < totals.total) {
      AppFeedback.warn(
        context,
        'Cash received is short by ₹${(totals.total - cashTendered).toStringAsFixed(0)}',
      );
      return;
    }
    if (_processingPayment.value != null) return;
    _processingPayment.value = paymentMode;

    final billType = _orderType == PosOrderType.dinein ? 'dine_in' : 'takeaway';

    try {
      final saved = await safeApiCall(
        () => Backend.createBill(
          companyId: user.companyId,
          billedBy: user.id,
          subtotal: totals.subtotal,
          taxAmount: totals.taxTotal,
          discountAmount: totals.discountAmount,
          discountType: totals.discountAmount > 0 ? _discountKind.wire : null,
          totalAmount: totals.total,
          paymentMode: paymentMode,
          billType: billType,
          billItems: [
            for (final ci in cart)
              ci.toBillItemJson(
                fallbackNotes: _orderNote.trim().isEmpty
                    ? null
                    : _orderNote.trim(),
              ),
          ],
        ),
        timeout: const Duration(seconds: 20),
      );

      final billNumber = saved['bill_number']?.toString() ?? 'Q-$tokenNumber';

      if (_autoPrintKot && mounted) {
        final coordinator = ref.read(printCoordinatorProvider(user.companyId));
        await coordinator.printKot(
          KotPrintRequest(
            kotNumber: 'Q-$tokenNumber',
            time: DateTime.now(),
            tableLabel: _orderType == PosOrderType.dinein && table != null
                ? table.tableNumber
                : (_orderType == PosOrderType.takeaway
                      ? 'Takeaway #$tokenNumber'
                      : 'Counter #$tokenNumber'),
            waiterName: user.fullName,
            items: [
              for (final ci in cart)
                KotPrintItem(
                  name: ci.itemName,
                  kitchenName: ci.variant?.kitchenName ?? ci.item.kitchenName,
                  qty: ci.qty,
                  notes: ci.notes,
                  categoryKey: categoryRouteKey(ci.item.sectionLabel),
                ),
            ],
          ),
        );
      }

      var printedThermal = false;
      if (_autoPrintBill && mounted) {
        printedThermal = await _tryThermalBillPrint(
          companyId: user.companyId,
          companyName: companyName,
          billNumber: billNumber,
          cart: cart,
          totals: totals,
          settings: settings,
          paymentMode: paymentMode,
          cashTendered: cashTendered,
          table: table,
          tokenNumber: tokenNumber,
          waiterName: user.fullName,
        );
      }

      ref.read(cartProvider(null).notifier).clear();
      ref.read(quickOrderTokenProvider.notifier).consumeNext();
      ref.read(discountProvider.notifier).reset();
      if (mounted) {
        setState(() {
          _discountValue = 0;
          _discountApproved = false;
          _customerName = '';
          _orderNote = '';
        });

        final navigator = Navigator.of(context);
        if (navigator.canPop()) navigator.pop();

        if (printedThermal) {
          AppFeedback.success(
            context,
            'Bill $billNumber settled ($paymentMode) & sent to printer',
          );
        } else {
          await _openSlipDialog(
            title: 'Bill',
            message: 'Bill $billNumber created via $paymentMode.',
            cart: cart,
            totals: totals,
            settings: settings,
            paymentMode: paymentMode,
            table: table,
            tokenNumber: tokenNumber,
            billNumber: billNumber,
          );
        }
      }
    } catch (e) {
      if (mounted) AppFeedback.toastError(context, e);
    } finally {
      if (mounted) _processingPayment.value = null;
    }
  }

  Future<bool> _tryThermalBillPrint({
    required String companyId,
    required String companyName,
    required String billNumber,
    required List<CartItem> cart,
    required PosTotals totals,
    required CompanySettings settings,
    required String paymentMode,
    required double? cashTendered,
    required CafeTable? table,
    required int tokenNumber,
    required String waiterName,
  }) async {
    final summary = await printCartBillThermal(
      context,
      companyId: companyId,
      billNumber: billNumber,
      cart: cart,
      subtotal: totals.subtotal,
      discountAmount: totals.discountAmount,
      cgst: totals.cgst,
      sgst: totals.sgst,
      serviceCharge: totals.serviceCharge,
      roundOff: totals.roundOff,
      total: totals.total,
      paymentMode: paymentMode,
      settings: settings,
      tableLabel: _orderType == PosOrderType.dinein && table != null
          ? table.tableNumber
          : (_orderType == PosOrderType.takeaway
                ? 'Takeaway #Q-$tokenNumber'
                : 'Quick #Q-$tokenNumber'),
      waiterName: _customerName.trim().isNotEmpty
          ? _customerName.trim()
          : waiterName,
      cashReceived: cashTendered,
    );
    return !summary.skipped && summary.allSent;
  }

  Future<void> _openSlipDialog({
    required String title,
    required String message,
    required List<CartItem> cart,
    required PosTotals totals,
    required CompanySettings settings,
    required String paymentMode,
    required CafeTable? table,
    required int tokenNumber,
    String? billNumber,
  }) {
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
    final details = <(String, String)>[
      (
        'Order',
        _orderType == PosOrderType.dinein && table != null
            ? 'Dine-In · ${table.tableNumber}'
            : (_orderType == PosOrderType.takeaway
                  ? 'Takeaway #Q-$tokenNumber'
                  : 'Quick #Q-$tokenNumber'),
      ),
      if (_customerName.trim().isNotEmpty) ('Guest', _customerName.trim()),
      ('Payment', paymentMode),
    ];
    return showSavedDialog(
      context,
      message: message,
      slipTitle: title,
      headerDetails: [if (billNumber != null) ('Bill #', billNumber)],
      table: slipTable,
      summary: [
        ('Subtotal', money(totals.subtotal)),
        if (totals.discountAmount > 0)
          ('Discount', '- ${money(totals.discountAmount)}'),
        if (settings.gstType == GstType.regular && totals.taxTotal > 0) ...[
          (
            settings.pricesIncludeGst ? 'CGST (incl.)' : 'CGST',
            money(totals.cgst),
          ),
          (
            settings.pricesIncludeGst ? 'SGST (incl.)' : 'SGST',
            money(totals.sgst),
          ),
        ],
        if (totals.packingCharge > 0)
          ('Packing Charge', money(totals.packingCharge)),
        if (totals.serviceCharge > 0)
          ('Service Charge', money(totals.serviceCharge)),
      ],
      total: ('TOTAL', money(totals.total)),
      details: details,
    );
  }

  Widget _buildMobileOrderPanel(
    List<CartItem> cart,
    PosTotals totals,
    CafeTable? resolvedTable,
    bool isDark,
    UserProfile user,
    CompanySettings settings,
    MenuTimingView timing,
    bool canDiscount,
    String companyName,
  ) {
    final accent = isDark ? AppColors.primaryAmber : AppColors.primaryOrange;
    final muted = isDark ? AppColors.textWhiteMuted : AppColors.textDarkMuted;
    final modeText = switch (_orderType) {
      PosOrderType.quick => 'Quick Bill',
      PosOrderType.takeaway => 'Takeaway',
      PosOrderType.dinein => resolvedTable?.tableNumber ?? 'Dine-In',
    };

    final isMobile = context.isCompactWindow;

    if (isMobile) {
      return Container(
        margin: EdgeInsets.fromLTRB(
          10,
          0,
          10,
          10 + MediaQuery.viewPaddingOf(context).bottom,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1F1D24) : const Color(0xFF1E1B18),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: AppColors.primaryAmber.withValues(alpha: 0.45),
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.28),
              blurRadius: 18,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${totals.itemCount} item${totals.itemCount == 1 ? '' : 's'} · $modeText',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.inter(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFFD6D3D1),
                    ),
                  ),
                  MoneyText(
                    '₹${totals.total.toStringAsFixed(0)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.jetBrainsMono(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: AppColors.accentGold,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            ElevatedButton.icon(
              onPressed: () => _showMobileSheet(
                cart: cart,
                totals: totals,
                settings: settings,
                timing: timing,
                canDiscount: canDiscount,
                user: user,
                companyName: companyName,
              ),
              icon: const Icon(Icons.receipt_long_rounded, size: 15),
              label: Text(
                'View Order',
                style: GoogleFonts.inter(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primaryOrange,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(11),
                ),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkElevated : AppColors.lightSurface,
        border: Border(top: BorderSide(color: accent, width: 1.5)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.14),
            blurRadius: 12,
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
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${totals.itemCount} item${totals.itemCount == 1 ? '' : 's'} · $modeText',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.inter(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: muted,
                    ),
                  ),
                  MoneyText(
                    '₹${totals.total.toStringAsFixed(0)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.jetBrainsMono(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: accent,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            ElevatedButton.icon(
              onPressed: () => _showMobileSheet(
                cart: cart,
                totals: totals,
                settings: settings,
                timing: timing,
                canDiscount: canDiscount,
                user: user,
                companyName: companyName,
              ),
              icon: const Icon(Icons.receipt_long_rounded, size: 15),
              label: Text(
                'View Order',
                style: GoogleFonts.inter(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF16A34A),
                foregroundColor: Colors.white,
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

  void _showMobileControlsSheet({
    required String companyId,
    required MenuTimingView timing,
    required bool companyAllowsImages,
  }) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => StatefulBuilder(
        builder: (sheetCtx, setSheetState) {
          final isDark = Theme.of(sheetCtx).brightness == Brightness.dark;
          final surface = isDark ? AppColors.darkSurface : Colors.white;
          final border = isDark
              ? AppColors.darkBorder
              : const Color(0xFFE5DDD2);
          final muted = isDark
              ? AppColors.textWhiteMuted
              : AppColors.textDarkMuted;
          final accent = isDark
              ? AppColors.primaryAmber
              : AppColors.primaryOrange;

          return Material(
            color: surface,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
            clipBehavior: Clip.antiAlias,
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                16,
                10,
                16,
                20 + MediaQuery.viewPaddingOf(sheetCtx).bottom,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 38,
                      height: 4,
                      margin: const EdgeInsets.only(bottom: 10),
                      decoration: BoxDecoration(
                        color: border,
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'POS Mobile Controls',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.spaceGrotesk(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close_rounded, size: 20),
                        visualDensity: VisualDensity.compact,
                        onPressed: () => Navigator.of(sheetCtx).pop(),
                      ),
                    ],
                  ),
                  if (timing.isConfigured) ...[
                    const SizedBox(height: 6),
                    Text(
                      'MENU TIMING SESSION',
                      style: GoogleFonts.inter(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.6,
                        color: muted,
                      ),
                    ),
                    const SizedBox(height: 6),
                    MenuTimingSegmentedBar(companyId: companyId, compact: true),
                  ],
                  if (companyAllowsImages) ...[
                    const SizedBox(height: 12),
                    Text(
                      'CARD DENSITY',
                      style: GoogleFonts.inter(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.6,
                        color: muted,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        for (final entry in const [
                          (PosGridDensity.photo, 'Photo'),
                          (PosGridDensity.densePhoto, 'Dense'),
                          (PosGridDensity.textOnly, 'Text'),
                        ])
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 2,
                              ),
                              child: InkWell(
                                onTap: () {
                                  ref
                                      .read(posGridDensityProvider.notifier)
                                      .setDensity(entry.$1);
                                  setSheetState(() {});
                                },
                                borderRadius: BorderRadius.circular(9),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 8,
                                  ),
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color:
                                        ref.read(posGridDensityProvider) ==
                                            entry.$1
                                        ? accent
                                        : (isDark
                                              ? AppColors.darkElevated
                                              : const Color(0xFFF2EEE8)),
                                    borderRadius: BorderRadius.circular(9),
                                  ),
                                  child: Text(
                                    entry.$2,
                                    style: GoogleFonts.inter(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color:
                                          ref.read(posGridDensityProvider) ==
                                              entry.$1
                                          ? Colors.white
                                          : null,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 10),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    secondary: Icon(Icons.category_rounded, color: accent),
                    title: Text(
                      'Show Category Pills',
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    value: _groupView,
                    activeTrackColor: accent,
                    onChanged: (v) {
                      setState(() => _groupView = v);
                      setSheetState(() {});
                    },
                  ),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    secondary: Icon(Icons.mic_rounded, color: accent),
                    title: Text(
                      'Voice AI Order',
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    value: _isVoiceAIEnabled,
                    activeTrackColor: accent,
                    onChanged: (v) {
                      setState(() => _isVoiceAIEnabled = v);
                      setSheetState(() {});
                    },
                  ),
                  const Divider(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Appearance',
                          style: GoogleFonts.inter(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: muted,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton.icon(
                        onPressed: () {
                          ref.read(isDarkModeProvider.notifier).toggle();
                          setSheetState(() {});
                        },
                        icon: Icon(
                          isDark
                              ? Icons.light_mode_rounded
                              : Icons.dark_mode_rounded,
                          size: 16,
                        ),
                        label: Text(isDark ? 'Light' : 'Dark'),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  /// Defaults to the first free table, but never swaps out one the cashier
  /// picked: if it got occupied meanwhile they must choose again.
  CafeTable? _resolveTable(List<CafeTable> freeTables) {
    final pickedId = _selectedTable?.id;
    return pickedId == null
        ? freeTables.firstOrNull
        : freeTables.where((t) => t.id == pickedId).firstOrNull;
  }

  void _showMobileSheet({
    required List<CartItem> cart,
    required PosTotals totals,
    required CompanySettings settings,
    required MenuTimingView timing,
    required bool canDiscount,
    required UserProfile user,
    required String companyName,
    Set<String> closedItemIds = const {},
  }) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => ValueListenableBuilder<int>(
        valueListenable: _sheetRevision,
        builder: (_, _, _) => Consumer(
          builder: (context, ref, _) {
            final liveCart = ref.watch(cartProvider(null));
            final freeTables =
                (ref.watch(tablesProvider(user.companyId)).value ??
                        const <CafeTable>[])
                    .where((t) => t.isFree)
                    .toList();
            final liveClosures = watchSessionClosures(ref, user.companyId);
            final liveClosedIds = {
              for (final ci in liveCart)
                if (!ci.isBuffet &&
                    liveClosures.isItemClosed(
                      ci.item.id,
                      variantId: ci.variant?.id,
                    ))
                  '${ci.item.id}|${ci.variant?.id ?? ''}',
            };
            final isDark = Theme.of(context).brightness == Brightness.dark;
            final mq = MediaQuery.of(context);
            final liveTotals = computePosTotals(
              cart: liveCart,
              settings: settings,
              discountKind: _discountKind,
              discountValue: _discountValue,
              allowDiscount: canDiscount && _orderType != PosOrderType.quick,
              packingEnabled: _packingEnabled,
              serviceEnabled: _serviceEnabled,
            );
            return Container(
              height: mq.size.height * 0.9,
              decoration: BoxDecoration(
                color: isDark ? AppColors.darkSurface : AppColors.lightSurface,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(24),
                ),
              ),
              child: ClipRRect(
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(24),
                ),
                child: _buildOrderDrawer(
                  cart: liveCart,
                  totals: liveTotals,
                  settings: settings,
                  timing: timing,
                  freeTables: freeTables,
                  resolvedTable: _resolveTable(freeTables),
                  tokenNumber: ref.watch(quickOrderTokenProvider),
                  canDiscount: canDiscount,
                  user: user,
                  companyName: companyName,
                  closedItemIds: liveClosedIds.isNotEmpty
                      ? liveClosedIds
                      : closedItemIds,
                  onCollapse: () => Navigator.of(context).pop(),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildEmptyState(
    bool isDark,
    MenuTimingView timing, {
    required bool hasFilters,
  }) {
    final muted = isDark ? AppColors.textWhiteMuted : AppColors.textDarkMuted;
    final accent = isDark ? AppColors.primaryAmber : AppColors.primaryOrange;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _PlateCutleryGraphic(isDark: isDark, muted: muted),
            const SizedBox(height: 12),
            Text(
              'No matching items',
              style: GoogleFonts.inter(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: isDark ? Colors.white : AppColors.textDark,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Try switching timing to All or clearing filters.',
              textAlign: TextAlign.center,
              style: GoogleFonts.inter(fontSize: 12.5, color: muted),
            ),
            if (hasFilters) ...[
              const SizedBox(height: 14),
              OutlinedButton.icon(
                onPressed: _clearAllFilters,
                icon: Icon(Icons.refresh_rounded, size: 16, color: accent),
                label: Text(
                  'Show all items',
                  style: GoogleFonts.inter(
                    fontWeight: FontWeight.w700,
                    color: accent,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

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

    return GridView.builder(
      padding: const EdgeInsets.all(14),
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 175,
        mainAxisExtent: 162,
        crossAxisSpacing: 10,
        mainAxisSpacing: 10,
      ),
      itemCount: 18,
      itemBuilder: (_, _) => Container(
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
            Expanded(child: shimmerBox(width: double.infinity, radius: 13)),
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
      ),
    );
  }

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
}

/// Fixed height of the search pill, kept exported for any layout callers.
const double kPosSearchPillHeight = 46;

/// Plate with fork and knife illustration matching the preview empty state.
class _PlateCutleryGraphic extends StatelessWidget {
  const _PlateCutleryGraphic({required this.isDark, required this.muted});

  final bool isDark;
  final Color muted;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: const Size(74, 52),
      painter: _PlateCutleryPainter(
        plateFill: isDark ? AppColors.darkSurface : Colors.white,
        plateBorder: isDark ? AppColors.darkBorder : const Color(0xFFD4C8B8),
        utensilColor: muted.withValues(alpha: 0.72),
      ),
    );
  }
}

class _PlateCutleryPainter extends CustomPainter {
  const _PlateCutleryPainter({
    required this.plateFill,
    required this.plateBorder,
    required this.utensilColor,
  });

  final Color plateFill;
  final Color plateBorder;
  final Color utensilColor;

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final cy = size.height / 2;
    final center = Offset(cx, cy);

    // Plate fill + outer rim + inner well
    canvas.drawCircle(center, 20, Paint()..color = plateFill);
    canvas.drawCircle(
      center,
      20,
      Paint()
        ..color = plateBorder
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0,
    );
    canvas.drawCircle(
      center,
      13.5,
      Paint()
        ..color = plateBorder.withValues(alpha: 0.75)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4,
    );

    final stroke = Paint()
      ..color = utensilColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.1
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    // Fork on the left
    const fx = 9.0;
    canvas.drawLine(Offset(fx, cy - 2), Offset(fx, cy + 18), stroke);
    for (final dx in const [-3.2, 0.0, 3.2]) {
      canvas.drawLine(
        Offset(fx + dx, cy - 17),
        Offset(fx + dx, cy - 7),
        stroke,
      );
    }
    final forkBridge = Path()
      ..moveTo(fx - 3.2, cy - 7)
      ..quadraticBezierTo(fx - 3.2, cy - 2.5, fx, cy - 2)
      ..quadraticBezierTo(fx + 3.2, cy - 2.5, fx + 3.2, cy - 7);
    canvas.drawPath(forkBridge, stroke);

    // Knife on the right
    const kx = 65.0;
    canvas.drawLine(Offset(kx, cy + 1), Offset(kx, cy + 18), stroke);
    final blade = Path()
      ..moveTo(kx, cy + 1)
      ..lineTo(kx, cy - 17)
      ..quadraticBezierTo(kx - 4.5, cy - 12, kx - 3.5, cy + 1)
      ..close();
    canvas.drawPath(
      blade,
      Paint()..color = utensilColor.withValues(alpha: 0.25),
    );
    canvas.drawPath(blade, stroke);
  }

  @override
  bool shouldRepaint(covariant _PlateCutleryPainter oldDelegate) =>
      oldDelegate.plateFill != plateFill ||
      oldDelegate.plateBorder != plateBorder ||
      oldDelegate.utensilColor != utensilColor;
}
