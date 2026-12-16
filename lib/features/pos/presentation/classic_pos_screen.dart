import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/backend/backend.dart';
import '../../../core/utils/api_helper.dart';
import '../../../core/utils/first_letter_caps_formatter.dart';
import '../../../core/widgets/network_error_view.dart';
import '../../../core/widgets/pos_widgets.dart';
import '../../../core/widgets/web_layout.dart';
import '../../../core/widgets/web_panel_controls.dart';
import '../../../models/company_settings.dart';
import '../../../models/master_lists.dart';
import '../../../models/models.dart';
import '../../../models/session_item_closure.dart';
import '../../../providers/providers.dart';
import '../../../core/access/access_guard.dart';
import '../../printing/bill_printing.dart';
import '../../../models/counter_billing.dart';
import '../models/pos_terminal_state.dart';
import '../widgets/menu_timing_chip.dart';
import 'package:cafe/core/widgets/money_text.dart';

/// Classic POS Screen — Traditional list-based UI
/// Left: Scrollable item list with groups | Right: Cart & bill
class ClassicPosScreen extends ConsumerStatefulWidget {
  const ClassicPosScreen({super.key});

  @override
  ConsumerState<ClassicPosScreen> createState() => _ClassicPosScreenState();
}

class _ClassicPosScreenState extends ConsumerState<ClassicPosScreen> {
  String _searchQuery = '';
  final _searchController = TextEditingController();
  String? _payingMode;

  List<Item>? _cachedMasterItems;
  List<ItemCategory>? _cachedMasterCategories;
  String? _cachedSearchQuery;
  List<Object>? _cachedRows;

  bool get _paying => _payingMode != null;

  /// Web: the side cart was closed with its ✕ — the item list takes the full
  /// width and the phone-style bottom bar / edge tab take over.
  bool _cartHidden = false;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cart = ref.watch(cartProvider(null));
    final cartNotifier = ref.read(cartProvider(null).notifier);
    final user = ref.watch(authStateProvider).value;

    if (user == null) return const SizedBox.shrink();

    final itemGroupsAsync = ref.watch(itemGroupsProvider(user.companyId));
    final settings =
        ref.watch(companySettingsProvider(user.companyId)).value ??
        CompanySettings(companyId: user.companyId);
    final canDiscount =
        ref.watch(currentAccessProvider).can('pos.discount') &&
        (settings.allowCustomDiscount || settings.discountPresets.isNotEmpty);
    final discount = canDiscount ? ref.watch(discountProvider) : 0.0;
    final totals = _totalsFor(cart, settings, discount);
    final subtotal = totals.subtotal;
    final discountAmount = totals.discountAmount;
    final total = totals.total;

    // `LayoutBuilder`, not `MediaQuery`, because this screen may be rendered
    // next to the permanent web nav panel (home_shell.dart) that eats 300px
    // of the actual window — MediaQuery would still report the full window
    // width and misjudge whether there's real room for a side-by-side cart.
    return LayoutBuilder(
      builder: (context, constraints) {
        final roomForPanel = constraints.maxWidth > 800;
        final isTablet = roomForPanel && !(WebLayout.enabled && _cartHidden);
        return Scaffold(
          body: SafeArea(
            child: Stack(
              children: [
                Row(
                  children: [
                    // ─── LEFT: Item List ────────────────────────
                    Expanded(
                      flex: isTablet ? 3 : 2,
                      child: Column(
                        children: [
                          // Header
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color: isDark
                                  ? AppColors.darkSurface
                                  : AppColors.lightSurface,
                              border: Border(
                                bottom: BorderSide(
                                  color: isDark
                                      ? AppColors.darkBorder.withValues(
                                          alpha: 0.2,
                                        )
                                      : AppColors.lightBorder.withValues(
                                          alpha: 0.3,
                                        ),
                                ),
                              ),
                            ),
                            child: Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.all(6),
                                  decoration: BoxDecoration(
                                    color: AppColors.accentTeal,
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: const Icon(
                                    Icons.list_alt_rounded,
                                    color: Colors.white,
                                    size: 20,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Text(
                                  'Classic POS',
                                  style: GoogleFonts.inter(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                const Spacer(),
                                PopupMenuButton<String>(
                                  icon: const Icon(
                                    Icons.dashboard_customize_rounded,
                                    size: 20,
                                  ),
                                  onSelected: (v) => ref
                                      .read(selectedUiThemeProvider.notifier)
                                      .setTheme(v),
                                  itemBuilder: (_) => const [
                                    PopupMenuItem(
                                      value: 'QUICK_BILL',
                                      child: Text('Quick Bill'),
                                    ),
                                    PopupMenuItem(
                                      value: 'MODERN',
                                      child: Text('Modern POS'),
                                    ),
                                    PopupMenuItem(
                                      value: 'CLASSIC',
                                      child: Text('Classic POS'),
                                    ),
                                  ],
                                ),
                                if (context.showScreenMenuButton)
                                  IconButton(
                                    icon: const Icon(
                                      Icons.menu_rounded,
                                      size: 20,
                                    ),
                                    onPressed: () =>
                                        Scaffold.of(context).openDrawer(),
                                  ),
                              ],
                            ),
                          ),

                          // Search
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                            child: TextField(
                              controller: _searchController,
                              textCapitalization: TextCapitalization.sentences,
                              inputFormatters: const [
                                FirstLetterCapsFormatter(),
                              ],
                              onChanged: (v) => setState(
                                () => _searchQuery = v.toLowerCase(),
                              ),
                              decoration: InputDecoration(
                                hintText: 'Search items...',
                                prefixIcon: const Icon(
                                  Icons.search_rounded,
                                  size: 20,
                                ),
                                isDense: true,
                                contentPadding: const EdgeInsets.symmetric(
                                  vertical: 12,
                                ),
                              ),
                            ),
                          ),

                          // Grouped item list
                          Expanded(
                            child: itemGroupsAsync.when(
                              data: (items) => _buildGroupedList(
                                items,
                                cart,
                                cartNotifier,
                                isDark,
                              ),
                              loading: () => const Center(
                                child: CircularProgressIndicator(),
                              ),
                              error: (e, _) => NetworkErrorView(
                                error: e,
                                onRetry: () => ref.invalidate(
                                  itemGroupsProvider(user.companyId),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),

                    // ─── RIGHT: Cart Panel (Tablet) ────────────
                    if (isTablet)
                      Container(
                        width: 340,
                        decoration: BoxDecoration(
                          color: isDark
                              ? AppColors.darkSurface
                              : AppColors.lightSurface,
                          border: Border(
                            left: BorderSide(
                              color: isDark
                                  ? AppColors.darkBorder.withValues(alpha: 0.3)
                                  : AppColors.lightBorder.withValues(
                                      alpha: 0.4,
                                    ),
                            ),
                          ),
                        ),
                        child: _buildCartPanel(
                          cart,
                          cartNotifier,
                          subtotal,
                          total,
                          discountAmount,
                          discount,
                          isDark,
                          user,
                          settings: settings,
                          onClose: WebLayout.enabled
                              ? () => setState(() => _cartHidden = true)
                              : null,
                        ),
                      ),
                  ],
                ),
                if (WebLayout.enabled && roomForPanel && _cartHidden)
                  Positioned(
                    right: 0,
                    top: 0,
                    bottom: 0,
                    child: Center(
                      child: PanelReopenTab(
                        edge: PanelEdge.right,
                        icon: Icons.shopping_cart_rounded,
                        label: 'Cart',
                        count: cart.length,
                        onPressed: () => setState(() => _cartHidden = false),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          // Mobile bottom bar
          bottomSheet: !isTablet && cart.isNotEmpty
              ? _buildMobileBar(
                  total,
                  cart.length,
                  isDark,
                  () => _openMobileCartSheet(
                    cartNotifier: cartNotifier,
                    isDark: isDark,
                    user: user,
                  ),
                )
              : null,
        );
      },
    );
  }

  List<Object> _computeGroupedRows(
    List<Item> masterItems,
    List<ItemCategory> masterCategories,
  ) {
    final byId = {for (final c in masterCategories) c.id: c};
    final byKey = {
      for (final c in masterCategories) c.name.trim().toLowerCase(): c,
    };
    String sectionOf(Item i) {
      final master =
          (i.categoryId != null ? byId[i.categoryId!] : null) ??
          (i.sectionLabel != null
              ? byKey[i.sectionLabel!.trim().toLowerCase()]
              : null);
      if (master != null) return master.name;
      final label = i.sectionLabel?.trim();
      return (label == null || label.isEmpty) ? 'Other' : label;
    }

    final orderedCats = orderMenuCategories(
      masterCategories: masterCategories,
      items: [
        for (final i in masterItems)
          (categoryId: i.categoryId, sectionLabel: i.sectionLabel),
      ],
    );
    final hasOther = masterItems.any((i) => sectionOf(i) == 'Other');
    final sections = [
      ...orderedCats.names,
      if (hasOther && !orderedCats.names.contains('Other')) 'Other',
    ];

    final grouped = <String, List<Item>>{};
    for (final i in masterItems) {
      if (!i.isAvailable) continue;
      if (_searchQuery.isNotEmpty &&
          !i.itemName.toLowerCase().contains(_searchQuery)) {
        continue;
      }
      final sec = sectionOf(i);
      (grouped[sec.toLowerCase()] ??= []).add(i);
    }

    final rows = <Object>[];
    for (final sectionName in sections) {
      final items = grouped[sectionName.toLowerCase()];
      if (items == null || items.isEmpty) continue;
      rows.add((
        name: sectionName,
        swatchArgb: parseMasterHexColor(orderedCats.colors[sectionName]),
        count: items.length,
      ));
      rows.addAll(items);
    }
    return rows;
  }

  Widget _buildGroupedList(
    List<Item> masterItems,
    List<CartItem> cart,
    CartNotifier cartNotifier,
    bool isDark,
  ) {
    final companyId = ref.watch(authStateProvider).value?.companyId;
    final masterCategories = companyId == null
        ? const <ItemCategory>[]
        : (ref.watch(itemCategoriesProvider(companyId)).value ??
              const <ItemCategory>[]);

    final List<Object> rows;
    if (identical(masterItems, _cachedMasterItems) &&
        identical(masterCategories, _cachedMasterCategories) &&
        _searchQuery == _cachedSearchQuery &&
        _cachedRows != null) {
      rows = _cachedRows!;
    } else {
      rows = _computeGroupedRows(masterItems, masterCategories);
      _cachedMasterItems = masterItems;
      _cachedMasterCategories = masterCategories;
      _cachedSearchQuery = _searchQuery;
      _cachedRows = rows;
    }

    final cartQtyByItem = <String, int>{};
    for (final ci in cart) {
      cartQtyByItem[ci.item.id] = (cartQtyByItem[ci.item.id] ?? 0) + ci.qty;
    }
    final user = ref.watch(authStateProvider).value;
    final closures = user != null
        ? watchSessionClosures(ref, user.companyId)
        : SessionClosureIndex.empty;

    return ListView.builder(
      padding: const EdgeInsets.only(bottom: 80),
      itemCount: rows.length,
      itemBuilder: (context, index) {
        final entry = rows[index];
        if (entry is ({String name, int? swatchArgb, int count})) {
          return Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            color: isDark
                ? AppColors.darkBg.withValues(alpha: 0.6)
                : AppColors.lightBg,
            child: Row(
              children: [
                if (entry.swatchArgb != null) ...[
                  Container(
                    width: 9,
                    height: 9,
                    decoration: BoxDecoration(
                      color: Color(entry.swatchArgb!),
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                Text(
                  entry.name.toUpperCase(),
                  style: GoogleFonts.inter(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1,
                    color: isDark
                        ? AppColors.textWhiteMuted
                        : AppColors.textDarkMuted,
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: isDark
                        ? AppColors.darkBorder.withValues(alpha: 0.3)
                        : AppColors.lightBorder.withValues(alpha: 0.4),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    '${entry.count}',
                    style: GoogleFonts.inter(
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          );
        }

        final item = entry as Item;
        final cartQty = cartQtyByItem[item.id] ?? 0;
        final isClosed = closures.isGroupClosedForCurrentSession(item);
        final closedSess = isClosed
            ? (closures.closedSessionNameFor(item.id) ??
                  closures.closedSessionNameFor(
                    item.id,
                    variantId: item.variants
                        .where((v) => v.isActive)
                        .firstOrNull
                        ?.id,
                  ))
            : null;

        return ListTile(
          key: ValueKey(item.id),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 2,
          ),
          title: Row(
            children: [
              Expanded(
                child: Text(
                  item.itemName,
                  style: GoogleFonts.inter(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    decoration: isClosed ? TextDecoration.lineThrough : null,
                    color: isClosed
                        ? (isDark
                              ? AppColors.textWhiteMuted
                              : AppColors.textDarkMuted)
                        : null,
                  ),
                ),
              ),
              if (isClosed)
                Container(
                  margin: const EdgeInsets.only(left: 8),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.error.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    closedSess == null
                        ? 'CLOSED'
                        : 'CLOSED · ${closedSess.toUpperCase()}',
                    style: GoogleFonts.inter(
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      color: AppColors.error,
                    ),
                  ),
                ),
            ],
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              MoneyText(
                '₹${item.rate.toStringAsFixed(0)}',
                style: GoogleFonts.inter(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: isClosed
                      ? (isDark
                            ? AppColors.textWhiteMuted
                            : AppColors.textDarkMuted)
                      : (isDark
                            ? AppColors.primaryAmber
                            : AppColors.primaryOrange),
                ),
              ),
              const SizedBox(width: 12),
              if (cartQty > 0 && !isClosed)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: isDark
                        ? AppColors.primaryAmber.withValues(alpha: 0.15)
                        : AppColors.primaryOrange.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    '× $cartQty',
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: isDark
                          ? AppColors.primaryAmber
                          : AppColors.primaryOrange,
                    ),
                  ),
                ),
              const SizedBox(width: 8),
              IconButton(
                icon: Icon(
                  isClosed
                      ? Icons.lock_outline_rounded
                      : Icons.add_circle_rounded,
                  color: isClosed
                      ? AppColors.error
                      : (isDark
                            ? AppColors.primaryAmber
                            : AppColors.primaryOrange),
                ),
                onPressed: () {
                  if (isClosed) {
                    AppFeedback.toastError(
                      context,
                      '${item.itemName} is closed${closedSess != null ? ' for $closedSess session' : ''}',
                    );
                    return;
                  }
                  _handleItemTap(item, cartNotifier);
                },
              ),
            ],
          ),
        );
      },
    );
  }

  void _handleItemTap(Item item, CartNotifier cartNotifier) {
    final user = ref.read(authStateProvider).value;
    final company = user != null
        ? ref.read(companyProvider(user.companyId)).value
        : null;
    final hasCompanyVariants = company?.hasItemVariants ?? false;

    if (hasCompanyVariants && item.hasVariants && item.variants.isNotEmpty) {
      _showVariantPicker(item: item, cartNotifier: cartNotifier);
    } else {
      cartNotifier.addItem(item);
    }
  }

  void _showVariantPicker({
    required Item item,
    required CartNotifier cartNotifier,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final user = ref.read(authStateProvider).value;
    final closures = user != null
        ? watchSessionClosures(ref, user.companyId)
        : SessionClosureIndex.empty;

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (context) => Container(
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: isDark ? AppColors.darkSurface : AppColors.lightSurface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  item.itemName,
                  style: GoogleFonts.inter(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close_rounded),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Choose your option',
              style: GoogleFonts.inter(
                fontSize: 13,
                color: isDark
                    ? AppColors.textWhiteMuted
                    : AppColors.textDarkMuted,
              ),
            ),
            const SizedBox(height: 16),
            ...item.variants.map((v) {
              final isClosed = closures.isItemClosed(item.id, variantId: v.id);
              final closedSess = isClosed
                  ? closures.closedSessionNameFor(item.id, variantId: v.id)
                  : null;
              return ListTile(
                contentPadding: EdgeInsets.zero,
                title: Row(
                  children: [
                    Expanded(
                      child: Text(
                        v.variantName,
                        style: GoogleFonts.inter(
                          fontWeight: FontWeight.w600,
                          decoration: isClosed
                              ? TextDecoration.lineThrough
                              : null,
                          color: isClosed
                              ? (isDark
                                    ? AppColors.textWhiteMuted
                                    : AppColors.textDarkMuted)
                              : null,
                        ),
                      ),
                    ),
                    if (isClosed)
                      Container(
                        margin: const EdgeInsets.only(left: 8),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.error.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          closedSess == null
                              ? 'CLOSED'
                              : 'CLOSED · ${closedSess.toUpperCase()}',
                          style: GoogleFonts.inter(
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            color: AppColors.error,
                          ),
                        ),
                      ),
                  ],
                ),
                trailing: MoneyText(
                  '₹${item.effectiveRateFor(v).toStringAsFixed(0)}',
                  style: GoogleFonts.inter(
                    fontWeight: FontWeight.w700,
                    color: isClosed
                        ? (isDark
                              ? AppColors.textWhiteMuted
                              : AppColors.textDarkMuted)
                        : (isDark
                              ? AppColors.primaryAmber
                              : AppColors.primaryOrange),
                  ),
                ),
                onTap: () {
                  if (isClosed) {
                    AppFeedback.toastError(
                      context,
                      '${v.variantName} is closed${closedSess != null ? ' for $closedSess session' : ''}',
                    );
                    return;
                  }
                  cartNotifier.addItem(item, v);
                  Navigator.pop(context);
                },
              );
            }),
            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }

  PosTotals _totalsFor(
    List<CartItem> cart,
    CompanySettings settings,
    double discountPercent,
  ) => computePosTotals(
    cart: cart,
    settings: settings,
    discountKind: DiscountKind.percent,
    discountValue: discountPercent,
    allowDiscount: discountPercent > 0,
    packingEnabled: false,
    serviceEnabled: false,
  );

  Widget _buildCartPanel(
    List<CartItem> cart,
    CartNotifier cartNotifier,
    double subtotal,
    double total,
    double discountAmount,
    double discount,
    bool isDark,
    UserProfile user, {
    required CompanySettings? settings,
    VoidCallback? onClose,
  }) {
    final enabledModes =
        (settings ?? CompanySettings(companyId: user.companyId))
            .enabledPaymentModes;
    return Column(
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Text(
                'Cart',
                style: GoogleFonts.inter(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Spacer(),
              if (cart.isNotEmpty)
                TextButton(
                  onPressed: () =>
                      ref.read(cartProvider(null).notifier).clear(),
                  child: Text(
                    'Clear',
                    style: GoogleFonts.inter(
                      color: AppColors.error,
                      fontSize: 12,
                    ),
                  ),
                ),
              if (onClose != null)
                PanelCloseButton(onPressed: onClose, tooltip: 'Close cart'),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: cart.isEmpty
              ? Center(
                  child: Text(
                    'Cart empty',
                    style: GoogleFonts.inter(
                      color: isDark
                          ? AppColors.textWhiteMuted
                          : AppColors.textDarkMuted,
                    ),
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  children: cart.map((ci) {
                    return CartItemRow(
                      cartItem: ci,
                      onIncrement: () => ref
                          .read(cartProvider(null).notifier)
                          .incrementQty(ci.item.id),
                      onDecrement: () => ref
                          .read(cartProvider(null).notifier)
                          .decrementQty(ci.item.id),
                      onRemove: () => ref
                          .read(cartProvider(null).notifier)
                          .removeItem(ci.item.id),
                    );
                  }).toList(),
                ),
        ),
        if (cart.isNotEmpty)
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              border: Border(
                top: BorderSide(
                  color: isDark
                      ? AppColors.darkBorder.withValues(alpha: 0.2)
                      : AppColors.lightBorder.withValues(alpha: 0.3),
                ),
              ),
            ),
            child: Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('Subtotal', style: GoogleFonts.inter(fontSize: 13)),
                    MoneyText(
                      '₹${subtotal.toStringAsFixed(0)}',
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                // Total less everything else shown is the GST and round-off.
                if (total - subtotal + discountAmount > 0.004) ...[
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('GST', style: GoogleFonts.inter(fontSize: 13)),
                      MoneyText(
                        '₹${(total - subtotal + discountAmount).toStringAsFixed(2)}',
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                ],
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Total',
                      style: GoogleFonts.inter(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    MoneyText(
                      '₹${total.toStringAsFixed(0)}',
                      style: GoogleFonts.inter(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        color: isDark
                            ? AppColors.primaryAmber
                            : AppColors.primaryOrange,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    for (var i = 0; i < enabledModes.length; i++) ...[
                      if (i > 0) const SizedBox(width: 6),
                      _payBtn(
                        _modeLabel(enabledModes[i]),
                        enabledModes[i].toUpperCase(),
                        _modeColor(enabledModes[i]),
                        () => _pay(
                          enabledModes[i].toUpperCase(),
                          total,
                          cart,
                          user,
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
      ],
    );
  }

  String _modeLabel(String mode) => switch (mode) {
    'upi' => 'UPI',
    'card' => 'Card',
    _ => 'Cash',
  };

  Color _modeColor(String mode) => switch (mode) {
    'upi' => AppColors.info,
    'card' => AppColors.warning,
    _ => AppColors.success,
  };

  Widget _payBtn(String label, String mode, Color color, VoidCallback onTap) {
    final isThisBusy = _payingMode == mode;
    return Expanded(
      child: ElevatedButton(
        onPressed: _paying ? null : onTap,
        style: ElevatedButton.styleFrom(
          backgroundColor: color,
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(vertical: 12),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        ),
        child: isThisBusy
            ? const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.white,
                ),
              )
            : Text(
                label,
                style: GoogleFonts.inter(
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                ),
              ),
      ),
    );
  }

  Widget _buildMobileBar(
    double total,
    int count,
    bool isDark,
    VoidCallback onOpenCart,
  ) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkElevated : AppColors.lightSurface,
        boxShadow: [
          BoxShadow(color: Colors.black.withValues(alpha: 0.1), blurRadius: 10),
        ],
      ),
      child: Row(
        children: [
          MoneyText(
            '$count items • ₹${total.toStringAsFixed(0)}',
            style: GoogleFonts.inter(fontSize: 16, fontWeight: FontWeight.w700),
          ),
          const Spacer(),
          ElevatedButton(
            onPressed: _paying ? null : onOpenCart,
            child: _paying
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('Pay'),
          ),
        ],
      ),
    );
  }

  void _openMobileCartSheet({
    required CartNotifier cartNotifier,
    required bool isDark,
    required UserProfile user,
  }) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetCtx) => Consumer(
        builder: (context, modalRef, _) {
          final liveCart = modalRef.watch(cartProvider(null));
          if (liveCart.isEmpty) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (sheetCtx.mounted && Navigator.of(sheetCtx).canPop()) {
                Navigator.of(sheetCtx).pop();
              }
            });
            return const SizedBox.shrink();
          }
          final settings = modalRef
              .watch(companySettingsProvider(user.companyId))
              .value;
          final canDiscount =
              modalRef.watch(currentAccessProvider).can('pos.discount') &&
              (settings?.allowCustomDiscount != false ||
                  (settings?.discountPresets.isNotEmpty ?? false));
          final disc = canDiscount ? modalRef.watch(discountProvider) : 0.0;
          final totals = _totalsFor(
            liveCart,
            settings ?? CompanySettings(companyId: user.companyId),
            disc,
          );
          final sub = totals.subtotal;
          final discAmt = totals.discountAmount;
          final tot = totals.total;
          return SafeArea(
            child: SizedBox(
              height: MediaQuery.sizeOf(context).height * 0.72,
              child: _buildCartPanel(
                liveCart,
                cartNotifier,
                sub,
                tot,
                discAmt,
                disc,
                isDark,
                user,
                settings: settings,
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _pay(
    String mode,
    double total,
    List<CartItem> cart,
    UserProfile user,
  ) async {
    if (_paying) return;
    setState(() => _payingMode = mode);
    try {
      if (!await ensureAccess(context, 'pos.bill') || !mounted) return;
      final settings =
          ref.read(companySettingsProvider(user.companyId)).value ??
          CompanySettings(companyId: user.companyId);
      final canDiscount =
          ref.read(currentAccessProvider).can('pos.discount') &&
          (settings.allowCustomDiscount || settings.discountPresets.isNotEmpty);
      final discount = canDiscount ? ref.read(discountProvider) : 0.0;
      final totals = _totalsFor(cart, settings, discount);
      final subtotal = totals.subtotal;
      final discountAmount = totals.discountAmount;
      final created = await safeApiCall(
        () => Backend.createBill(
          companyId: user.companyId,
          billedBy: user.id,
          subtotal: subtotal,
          discountAmount: discountAmount,
          totalAmount: total,
          paymentMode: mode,
          billItems: [for (final ci in cart) ci.toBillItemJson()],
        ),
        timeout: const Duration(seconds: 20),
      );
      final billNo = (created['bill_number'] as String?) ?? 'BILL';
      if (mounted) {
        final printSummary = await printCartBillThermal(
          context,
          companyId: user.companyId,
          billNumber: billNo,
          cart: cart,
          subtotal: subtotal,
          discountAmount: discountAmount,
          discountLabel: discount > 0
              ? 'Discount (${discount.toStringAsFixed(0)}%)'
              : null,
          cgst: totals.cgst,
          sgst: totals.sgst,
          roundOff: totals.roundOff,
          total: total,
          paymentMode: mode,
          settings: settings,
          waiterName: user.fullName,
        );
        ref.read(cartProvider(null).notifier).clear();
        ref.read(discountProvider.notifier).reset();
        if (!mounted) return;
        if (!printSummary.skipped) {
          final msg =
              '₹${total.toStringAsFixed(0)} via $mode · ${printSummary.message('Bill $billNo')}';
          if (printSummary.allSent) {
            AppFeedback.success(context, msg);
          } else {
            AppFeedback.warn(context, msg);
          }
        } else {
          AppFeedback.success(
            context,
            '₹${total.toStringAsFixed(0)} via $mode',
          );
        }
      }
    } catch (e) {
      if (mounted) AppFeedback.toastError(context, e);
    } finally {
      if (mounted) setState(() => _payingMode = null);
    }
  }
}
