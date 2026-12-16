import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/backend/backend.dart';
import '../../../core/utils/api_helper.dart';
import '../../../core/widgets/network_error_view.dart';

import '../../../models/company_settings.dart';
import '../../../models/models.dart';
import '../../../models/session_item_closure.dart';
import '../../../providers/providers.dart';
import '../../../core/access/access_guard.dart';
import '../../printing/bill_printing.dart';
import '../../../models/counter_billing.dart';
import '../models/pos_terminal_state.dart';
import '../widgets/menu_timing_chip.dart';
import 'package:cafe/core/widgets/money_text.dart';

/// Quick Bill Screen — tea shops, fast billing
/// Minimal UI — just a grid of items and instant billing
class QuickBillScreen extends ConsumerStatefulWidget {
  const QuickBillScreen({super.key});

  @override
  ConsumerState<QuickBillScreen> createState() => _QuickBillScreenState();
}

class _QuickBillScreenState extends ConsumerState<QuickBillScreen> {
  String? _payingMode;
  bool _signingOut = false;

  List<Item>? _cachedItems;
  List<Item>? _cachedAvailableItems;

  bool get _paying => _payingMode != null;

  Future<void> _signOut() async {
    if (_signingOut || _paying) return;
    setState(() => _signingOut = true);
    try {
      await ref.read(authStateProvider.notifier).signOut();
    } finally {
      if (mounted) setState(() => _signingOut = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final cart = ref.watch(cartProvider(null));
    final cartNotifier = ref.read(cartProvider(null).notifier);
    final authState = ref.watch(authStateProvider);
    final user = authState.value;

    if (user == null) return const SizedBox.shrink();

    final itemGroupsAsync = ref.watch(itemGroupsProvider(user.companyId));
    // Quick Bill never exposes or applies discounts, regardless of stale provider state.
    final settings =
        ref.watch(companySettingsProvider(user.companyId)).value ??
        CompanySettings(companyId: user.companyId);
    final total = _totalsFor(cart, settings).total;
    final enabledModes = settings.enabledPaymentModes;

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            // ─── Header ────────────────────────────────
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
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
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: AppColors.accentCoral,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(
                      Icons.bolt_rounded,
                      color: Colors.white,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    'Quick Bill',
                    style: GoogleFonts.inter(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const Spacer(),
                  if (cart.isNotEmpty)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: isDark
                            ? AppColors.primaryAmber.withValues(alpha: 0.15)
                            : AppColors.primaryOrange.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: MoneyText(
                        '₹${total.toStringAsFixed(0)}',
                        style: GoogleFonts.inter(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: isDark
                              ? AppColors.primaryAmber
                              : AppColors.primaryOrange,
                        ),
                      ),
                    ),
                  const SizedBox(width: 8),
                  PopupMenuButton<String>(
                    icon: const Icon(
                      Icons.dashboard_customize_rounded,
                      size: 20,
                    ),
                    onSelected: (value) {
                      ref
                          .read(selectedUiThemeProvider.notifier)
                          .setTheme(value);
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(
                        value: 'QUICK_BILL',
                        child: Text('Quick Bill'),
                      ),
                      PopupMenuItem(value: 'MODERN', child: Text('Modern POS')),
                      PopupMenuItem(
                        value: 'CLASSIC',
                        child: Text('Classic POS'),
                      ),
                    ],
                  ),
                  IconButton(
                    icon: _signingOut
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.logout_rounded, size: 20),
                    onPressed: _signingOut || _paying ? null : _signOut,
                  ),
                ],
              ),
            ),

            Expanded(
              child: itemGroupsAsync.when(
                data: (items) {
                  final List<Item> filteredItems;
                  if (identical(items, _cachedItems) &&
                      _cachedAvailableItems != null) {
                    filteredItems = _cachedAvailableItems!;
                  } else {
                    filteredItems = items.where((i) => i.isAvailable).toList();
                    _cachedItems = items;
                    _cachedAvailableItems = filteredItems;
                  }

                  if (filteredItems.isEmpty) {
                    return Center(
                      child: Text(
                        'No items available',
                        style: GoogleFonts.inter(
                          color: isDark
                              ? AppColors.textWhiteMuted
                              : AppColors.textDarkMuted,
                        ),
                      ),
                    );
                  }

                  // A fixed 4 columns leaves tiles huge and sparse on a
                  // desktop-width window — one more column per ~220px of
                  // actual available width (LayoutBuilder, not MediaQuery,
                  // since this may sit next to the permanent web nav panel).
                  return LayoutBuilder(
                    builder: (context, constraints) {
                      final cols = (constraints.maxWidth / 220).floor().clamp(
                        4,
                        10,
                      );
                      final closures = watchSessionClosures(
                        ref,
                        user.companyId,
                      );
                      final cartQtyByItem = <String, int>{};
                      for (final ci in cart) {
                        cartQtyByItem[ci.item.id] =
                            (cartQtyByItem[ci.item.id] ?? 0) + ci.qty;
                      }
                      return GridView.builder(
                        scrollCacheExtent: const ScrollCacheExtent.pixels(600),
                        padding: const EdgeInsets.all(12),
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: cols,
                          childAspectRatio: 1.5,
                          crossAxisSpacing: 8,
                          mainAxisSpacing: 8,
                        ),
                        itemCount: filteredItems.length,
                        itemBuilder: (context, index) {
                          final item = filteredItems[index];
                          final cartQty = cartQtyByItem[item.id] ?? 0;
                          final isClosed = closures
                              .isGroupClosedForCurrentSession(item);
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

                          return _QuickItemTile(
                            key: ValueKey(item.id),
                            item: item,
                            qty: cartQty,
                            isClosed: isClosed,
                            closedLabel: closedSess,
                            onTap: () {
                              if (isClosed) {
                                AppFeedback.toastError(
                                  context,
                                  '${item.itemName} is closed${closedSess != null ? ' for $closedSess session' : ''}',
                                );
                                return;
                              }
                              _handleItemTap(context, ref, item, cartNotifier);
                            },
                            isDark: isDark,
                          );
                        },
                      );
                    },
                  );
                },
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (e, _) => NetworkErrorView(
                  error: e,
                  onRetry: () =>
                      ref.invalidate(itemGroupsProvider(user.companyId)),
                ),
              ),
            ),

            // ─── Bottom Billing Strip ──────────────────
            if (cart.isNotEmpty)
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: isDark
                      ? AppColors.darkElevated
                      : AppColors.lightElevated,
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
                    // Cart summary
                    Row(
                      children: [
                        Expanded(
                          child: Wrap(
                            spacing: 4,
                            runSpacing: 4,
                            children: cart
                                .map(
                                  (ci) => Chip(
                                    label: Text(
                                      '${ci.itemName} ×${ci.qty}',
                                      style: const TextStyle(fontSize: 11),
                                    ),
                                    deleteIcon: const Icon(
                                      Icons.close,
                                      size: 14,
                                    ),
                                    onDeleted: () => ref
                                        .read(cartProvider(null).notifier)
                                        .removeItem(ci.item.id),
                                    visualDensity: VisualDensity.compact,
                                  ),
                                )
                                .toList(),
                          ),
                        ),
                        TextButton(
                          onPressed: () =>
                              ref.read(cartProvider(null).notifier).clear(),
                          child: Text(
                            'Clear',
                            style: GoogleFonts.inter(
                              color: AppColors.error,
                              fontWeight: FontWeight.w600,
                              fontSize: 12,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    // Total + Pay
                    Row(
                      children: [
                        MoneyText(
                          'Total: ₹${total.toStringAsFixed(0)}',
                          style: GoogleFonts.inter(
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                            color: isDark
                                ? AppColors.primaryAmber
                                : AppColors.primaryOrange,
                          ),
                        ),
                        const Spacer(),
                        for (var i = 0; i < enabledModes.length; i++) ...[
                          if (i > 0) const SizedBox(width: 8),
                          _quickPayBtn(
                            switch (enabledModes[i]) {
                              'upi' => 'UPI',
                              'card' => 'Card',
                              _ => 'Cash',
                            },
                            enabledModes[i].toUpperCase(),
                            switch (enabledModes[i]) {
                              'upi' => AppColors.info,
                              'card' => AppColors.warning,
                              _ => AppColors.success,
                            },
                            () => _pay(
                              context,
                              ref,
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
              ).animate().fadeIn(duration: 200.ms),
          ],
        ),
      ),
    );
  }

  Widget _quickPayBtn(
    String label,
    String mode,
    Color color,
    VoidCallback onTap,
  ) {
    final isThisBusy = _payingMode == mode;
    return ElevatedButton(
      onPressed: _paying ? null : onTap,
      style: ElevatedButton.styleFrom(
        backgroundColor: color,
        foregroundColor: Colors.white,
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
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
    );
  }

  PosTotals _totalsFor(List<CartItem> cart, CompanySettings settings) =>
      computePosTotals(
        cart: cart,
        settings: settings,
        discountKind: DiscountKind.percent,
        discountValue: 0,
        allowDiscount: false,
        packingEnabled: false,
        serviceEnabled: false,
      );

  Future<void> _pay(
    BuildContext context,
    WidgetRef ref,
    String mode,
    double total,
    List<CartItem> cart,
    UserProfile user,
  ) async {
    if (_paying) return;
    setState(() => _payingMode = mode);
    try {
      if (!await ensureAccess(context, 'pos.bill') || !context.mounted) return;
      const discountAmount = 0.0;
      final settings =
          ref.read(companySettingsProvider(user.companyId)).value ??
          CompanySettings(companyId: user.companyId);
      final totals = _totalsFor(cart, settings);
      final subtotal = totals.subtotal;
      final created = await safeApiCall(
        () => Backend.createBill(
          companyId: user.companyId,
          billedBy: user.id,
          subtotal: subtotal,
          discountAmount: discountAmount,
          discountType: 'percent',
          totalAmount: total,
          paymentMode: mode,
          billItems: [for (final ci in cart) ci.toBillItemJson()],
        ),
        timeout: const Duration(seconds: 20),
      );
      final billNo = (created['bill_number'] as String?) ?? 'BILL';
      if (context.mounted) {
        final printSummary = await printCartBillThermal(
          context,
          companyId: user.companyId,
          billNumber: billNo,
          cart: cart,
          subtotal: subtotal,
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
        if (!context.mounted) return;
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
      if (context.mounted) AppFeedback.toastError(context, e);
    } finally {
      if (mounted) setState(() => _payingMode = null);
    }
  }

  void _handleItemTap(
    BuildContext context,
    WidgetRef ref,
    Item item,
    CartNotifier cartNotifier,
  ) {
    final user = ref.read(authStateProvider).value;
    final company = user != null
        ? ref.read(companyProvider(user.companyId)).value
        : null;
    final hasCompanyVariants = company?.hasItemVariants ?? false;

    if (hasCompanyVariants && item.hasVariants && item.variants.isNotEmpty) {
      _showVariantPicker(context, ref, item, cartNotifier);
    } else {
      cartNotifier.addItem(item);
    }
  }

  void _showVariantPicker(
    BuildContext context,
    WidgetRef ref,
    Item item,
    CartNotifier cartNotifier,
  ) {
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
}

/// Quick item tile - compact, touch-friendly
class _QuickItemTile extends StatelessWidget {
  final Item item;
  final int qty;
  final VoidCallback onTap;
  final bool isDark;
  final bool isClosed;
  final String? closedLabel;

  const _QuickItemTile({
    super.key,
    required this.item,
    required this.qty,
    required this.onTap,
    required this.isDark,
    this.isClosed = false,
    this.closedLabel,
  });

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: isClosed ? 0.78 : 1.0,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: isClosed
                  ? AppColors.error.withValues(alpha: isDark ? 0.12 : 0.06)
                  : (qty > 0
                        ? (isDark
                              ? AppColors.primaryAmber.withValues(alpha: 0.12)
                              : AppColors.primaryOrange.withValues(alpha: 0.08))
                        : (isDark ? AppColors.darkCard : AppColors.lightCard)),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: isClosed
                    ? AppColors.error.withValues(alpha: 0.5)
                    : (qty > 0
                          ? (isDark
                                ? AppColors.primaryAmber
                                : AppColors.primaryOrange)
                          : (isDark
                                ? AppColors.darkBorder.withValues(alpha: 0.3)
                                : AppColors.lightBorder.withValues(
                                    alpha: 0.4,
                                  ))),
                width: isClosed ? 1.3 : (qty > 0 ? 1.5 : 1),
              ),
            ),
            child: Stack(
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      item.itemName,
                      style: GoogleFonts.inter(
                        fontSize: 13,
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
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 4),
                    Row(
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
                        if (isClosed) ...[
                          const SizedBox(width: 6),
                          Flexible(
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 5,
                                vertical: 1,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.error.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(5),
                              ),
                              child: Text(
                                closedLabel == null
                                    ? 'CLOSED'
                                    : 'CLOSED · $closedLabel',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.inter(
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.error,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
                if (isClosed)
                  const Positioned(
                    top: 0,
                    right: 0,
                    child: Icon(
                      Icons.lock_outline_rounded,
                      size: 16,
                      color: AppColors.error,
                    ),
                  )
                else if (qty > 0)
                  Positioned(
                    top: 0,
                    right: 0,
                    child: Container(
                      width: 22,
                      height: 22,
                      decoration: BoxDecoration(
                        color: isDark
                            ? AppColors.primaryAmber
                            : AppColors.primaryOrange,
                        shape: BoxShape.circle,
                      ),
                      child: Center(
                        child: Text(
                          '$qty',
                          style: GoogleFonts.inter(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                      ),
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
