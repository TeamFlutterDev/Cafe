import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/utils/first_letter_caps_formatter.dart';
import '../../../core/widgets/pos_widgets.dart';
import '../../../core/widgets/window_class.dart';
import '../../../models/company_settings.dart';
import '../../../models/counter_billing.dart';
import '../../../models/models.dart';
import '../models/pos_terminal_state.dart';
import 'menu_timing_chip.dart';
import 'package:cafe/core/widgets/money_text.dart';

enum _HeaderSheetTab { none, options, discount }

/// Right Order & Billing Drawer for the Main POS Terminal.
///
/// Layout matches the approved preview:
/// - **Top Header**: Order setup, `Options & Print` dropdown trigger, Order Type
///   (`Quick Bill` / `Takeaway` / `Dine-In`), Customer/Table/Discount context.
/// - **Middle**: Scrollable item list with per-item notes & clean quantity controls.
/// - **Bottom Footer**: Pure settlement zone — `Subtotal`, `CGST`/`SGST`
///   (visible by default), `Payable Total`, Cash Change calculator (visible by
///   default), `Hold` + direct payment buttons (`Cash` / `UPI` / `Card`).
class PosOrderDrawer extends ConsumerStatefulWidget {
  const PosOrderDrawer({
    super.key,
    required this.cart,
    required this.totals,
    required this.settings,
    required this.timing,
    required this.freeTables,
    required this.tokenNumber,
    required this.orderType,
    required this.selectedTable,
    required this.pax,
    required this.customerName,
    required this.orderNote,
    required this.canDiscount,
    required this.discountApproved,
    required this.discountKind,
    required this.discountValue,
    required this.autoPrintBill,
    required this.autoPrintKot,
    required this.packingEnabled,
    required this.serviceEnabled,
    required this.showGstAndCash,
    required this.processingPayment,
    this.onCollapse,
    required this.onOrderTypeChanged,
    required this.onTableSelected,
    required this.onPaxChanged,
    required this.onCustomerChanged,
    required this.onOrderNoteChanged,
    required this.onClearCart,
    required this.onIncrementItem,
    required this.onDecrementItem,
    required this.onRemoveItem,
    required this.onEditItemNote,
    required this.onClearItemNote,
    required this.onToggleAutoPrintBill,
    required this.onToggleAutoPrintKot,
    required this.onTogglePacking,
    required this.onToggleService,
    required this.onToggleGstAndCash,
    required this.onSetDiscount,
    required this.onRequestDiscountApproval,
    required this.onPrintPreBill,
    required this.onPreviewSlip,
    required this.onHoldOrder,
    required this.onPay,
    required this.onSendDineInKot,
    this.closedItemIds = const {},
  });

  final List<CartItem> cart;
  final PosTotals totals;
  final CompanySettings settings;
  final MenuTimingView timing;
  final Set<String> closedItemIds;

  /// Free tables only; occupied ones are managed from the Tables screen.
  final List<CafeTable> freeTables;
  final int tokenNumber;
  final PosOrderType orderType;
  final CafeTable? selectedTable;
  final int pax;
  final String customerName;
  final String orderNote;
  final bool canDiscount;
  final bool discountApproved;
  final DiscountKind discountKind;
  final double discountValue;
  final bool autoPrintBill;
  final bool autoPrintKot;
  final bool packingEnabled;
  final bool serviceEnabled;
  final bool showGstAndCash;
  final ValueNotifier<String?> processingPayment;
  final VoidCallback? onCollapse;
  final ValueChanged<PosOrderType> onOrderTypeChanged;
  final ValueChanged<CafeTable> onTableSelected;
  final ValueChanged<int> onPaxChanged;
  final ValueChanged<String> onCustomerChanged;
  final ValueChanged<String> onOrderNoteChanged;
  final VoidCallback onClearCart;
  final void Function(CartItem ci) onIncrementItem;
  final void Function(CartItem ci) onDecrementItem;
  final void Function(CartItem ci) onRemoveItem;
  final void Function(CartItem ci) onEditItemNote;
  final void Function(CartItem ci) onClearItemNote;
  final ValueChanged<bool> onToggleAutoPrintBill;
  final ValueChanged<bool> onToggleAutoPrintKot;
  final ValueChanged<bool> onTogglePacking;
  final ValueChanged<bool> onToggleService;
  final ValueChanged<bool> onToggleGstAndCash;
  final void Function(DiscountKind kind, double value) onSetDiscount;
  final Future<bool> Function() onRequestDiscountApproval;
  final VoidCallback onPrintPreBill;
  final VoidCallback onPreviewSlip;
  final VoidCallback onHoldOrder;
  final void Function(String paymentMode, double? cashTendered) onPay;
  final VoidCallback onSendDineInKot;

  @override
  ConsumerState<PosOrderDrawer> createState() => _PosOrderDrawerState();
}

class _PosOrderDrawerState extends ConsumerState<PosOrderDrawer> {
  _HeaderSheetTab _sheetTab = _HeaderSheetTab.none;
  bool _customerOpen = false;
  bool _customDiscOpen = false;
  final _cashCtrl = TextEditingController();
  final _custCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();
  final _discCtrl = TextEditingController();

  @override
  void didUpdateWidget(covariant PosOrderDrawer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.cart.isEmpty && _sheetTab != _HeaderSheetTab.none) {
      _sheetTab = _HeaderSheetTab.none;
    }
    if (widget.customerName != _custCtrl.text) {
      _custCtrl.text = widget.customerName;
    }
    if (widget.orderNote != _noteCtrl.text) {
      _noteCtrl.text = widget.orderNote;
    }
    if (widget.cart.isEmpty && _cashCtrl.text.isNotEmpty) {
      _cashCtrl.clear();
    }
    if (widget.discountValue == 0 &&
        _discCtrl.text.isNotEmpty &&
        !_customDiscOpen) {
      _discCtrl.clear();
    }
  }

  @override
  void dispose() {
    _cashCtrl.dispose();
    _custCtrl.dispose();
    _noteCtrl.dispose();
    _discCtrl.dispose();
    super.dispose();
  }

  bool get _discountAvailableHere =>
      widget.canDiscount && widget.orderType != PosOrderType.quick;

  double? get _cashTendered => double.tryParse(_cashCtrl.text.trim());

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? AppColors.darkBg : AppColors.lightBg;
    final surface = isDark ? AppColors.darkSurface : AppColors.lightSurface;
    final border = isDark ? AppColors.darkBorder : const Color(0xFFE5DDD2);

    return Material(
      color: surface,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildHeader(isDark, surface, border),
          Expanded(
            child: Stack(
              children: [
                Container(
                  color: bg,
                  child: widget.cart.isEmpty
                      ? _buildEmptyCart(isDark)
                      : ListView.builder(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                          itemCount: widget.cart.length,
                          itemBuilder: (_, i) {
                            final ci = widget.cart[i];
                            return CartItemRow(
                              cartItem: ci,
                              largeText: true,
                              isOutOfTime: widget.timing.isOutOfTime(
                                ci.item.id,
                              ),
                              isSessionClosed:
                                  !ci.isBuffet &&
                                  (widget.closedItemIds.contains(ci.item.id) ||
                                      widget.closedItemIds.contains(
                                        '${ci.item.id}|${ci.variant?.id ?? ''}',
                                      )),
                              onIncrement: () => widget.onIncrementItem(ci),
                              onDecrement: () => widget.onDecrementItem(ci),
                              onRemove: () => widget.onRemoveItem(ci),
                              onEditNote: () => widget.onEditItemNote(ci),
                              onClearNote: () => widget.onClearItemNote(ci),
                            );
                          },
                        ),
                ),
                if (_sheetTab != _HeaderSheetTab.none) ...[
                  Positioned.fill(
                    child: GestureDetector(
                      onTap: () =>
                          setState(() => _sheetTab = _HeaderSheetTab.none),
                      child: ColoredBox(
                        color: Colors.black.withValues(alpha: 0.22),
                      ),
                    ),
                  ),
                  Positioned(
                    top: 6,
                    left: 10,
                    right: 10,
                    child: _buildDropdownSheet(isDark, surface, border),
                  ),
                ],
              ],
            ),
          ),
          if (widget.cart.isNotEmpty) _buildFooter(isDark, surface, border),
        ],
      ),
    );
  }

  Widget _buildHeader(bool isDark, Color surface, Color border) {
    final accent = isDark ? AppColors.primaryAmber : AppColors.primaryOrange;
    final muted = isDark ? AppColors.textWhiteMuted : AppColors.textDarkMuted;
    final soft = isDark ? AppColors.darkElevated : const Color(0xFFF2EEE8);

    final tokenLabel =
        widget.orderType == PosOrderType.dinein && widget.selectedTable != null
        ? widget.selectedTable!.tableNumber
        : '#Q-${widget.tokenNumber}';
    final subtitle = switch (widget.orderType) {
      PosOrderType.quick => 'Counter · Instant Billing',
      PosOrderType.takeaway => 'Takeaway Parcel',
      PosOrderType.dinein => 'Dine-In · ${widget.pax} Guests',
    };

    final optLabel = widget.autoPrintBill
        ? (widget.autoPrintKot ? 'Print: Bill+KOT' : 'Print: Auto')
        : 'Options';
    final optOpen = _sheetTab == _HeaderSheetTab.options;

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 11, 10, 9),
      decoration: BoxDecoration(
        color: surface,
        border: Border(bottom: BorderSide(color: border)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Icon(Icons.bolt_rounded, size: 17, color: accent),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: 'Quick Order ',
                            style: GoogleFonts.inter(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.3,
                              color: isDark ? Colors.white : AppColors.textDark,
                            ),
                          ),
                          TextSpan(
                            text: tokenLabel,
                            style: GoogleFonts.jetBrainsMono(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: accent,
                            ),
                          ),
                        ],
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: muted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 4),
              // Unified Options & Print trigger at TOP of drawer
              InkWell(
                onTap: () => setState(() {
                  _sheetTab = optOpen
                      ? _HeaderSheetTab.none
                      : _HeaderSheetTab.options;
                }),
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  height: 32,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  decoration: BoxDecoration(
                    color: optOpen
                        ? accent
                        : (widget.autoPrintBill
                              ? AppColors.success.withValues(alpha: 0.14)
                              : soft),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: optOpen
                          ? accent
                          : (widget.autoPrintBill
                                ? AppColors.success.withValues(alpha: 0.4)
                                : border),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.tune_rounded,
                        size: 13,
                        color: optOpen
                            ? Colors.white
                            : (widget.autoPrintBill
                                  ? AppColors.success
                                  : (isDark
                                        ? Colors.white
                                        : AppColors.textDark)),
                      ),
                      // Phones: icon only, so the title and table number fit.
                      if (!context.isCompactWindow) ...[
                        const SizedBox(width: 4),
                        Text(
                          optLabel,
                          style: GoogleFonts.inter(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: optOpen
                                ? Colors.white
                                : (widget.autoPrintBill
                                      ? AppColors.success
                                      : (isDark
                                            ? Colors.white
                                            : AppColors.textDark)),
                          ),
                        ),
                      ],
                      const SizedBox(width: 2),
                      Icon(
                        Icons.arrow_drop_down_rounded,
                        size: 15,
                        color: optOpen
                            ? Colors.white
                            : (widget.autoPrintBill
                                  ? AppColors.success
                                  : muted),
                      ),
                    ],
                  ),
                ),
              ),
              if (widget.cart.isNotEmpty) ...[
                const SizedBox(width: 4),
                InkWell(
                  onTap: widget.onClearCart,
                  borderRadius: BorderRadius.circular(8),
                  child: Container(
                    height: 32,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: AppColors.error.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      'Clear',
                      style: GoogleFonts.inter(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.error,
                      ),
                    ),
                  ),
                ),
              ],
              if (widget.onCollapse != null) ...[
                const SizedBox(width: 4),
                Tooltip(
                  message: 'Hide drawer',
                  child: InkWell(
                    onTap: widget.onCollapse,
                    borderRadius: BorderRadius.circular(8),
                    child: Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        color: accent.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: accent.withValues(alpha: 0.35),
                        ),
                      ),
                      child: Icon(
                        Icons.keyboard_double_arrow_right_rounded,
                        size: 16,
                        color: accent,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 8),

          // Order Type Segmented Switcher
          Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: soft,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: border),
            ),
            child: Row(
              children: [
                _OrderTypeTab(
                  label: 'Quick Bill',
                  icon: Icons.bolt_rounded,
                  selected: widget.orderType == PosOrderType.quick,
                  isDark: isDark,
                  onTap: () => widget.onOrderTypeChanged(PosOrderType.quick),
                ),
                _OrderTypeTab(
                  label: 'Takeaway',
                  icon: Icons.shopping_bag_outlined,
                  selected: widget.orderType == PosOrderType.takeaway,
                  isDark: isDark,
                  onTap: () => widget.onOrderTypeChanged(PosOrderType.takeaway),
                ),
                _OrderTypeTab(
                  label: 'Dine-In',
                  icon: Icons.table_restaurant_rounded,
                  selected: widget.orderType == PosOrderType.dinein,
                  isDark: isDark,
                  onTap: () => widget.onOrderTypeChanged(PosOrderType.dinein),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),

          // Context Strip: Tables (for Dine-In) + Customer/Note + Optional Discount
          if (widget.orderType == PosOrderType.dinein) ...[
            SizedBox(
              height: 32,
              child: widget.freeTables.isEmpty
                  ? Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        'No free tables',
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: muted,
                        ),
                      ),
                    )
                  : ListView(
                      scrollDirection: Axis.horizontal,
                      children: [
                        for (final t in widget.freeTables) ...[
                          InkWell(
                            onTap: () => widget.onTableSelected(t),
                            borderRadius: BorderRadius.circular(7),
                            child: Container(
                              alignment: Alignment.center,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 11,
                              ),
                              decoration: BoxDecoration(
                                color: widget.selectedTable?.id == t.id
                                    ? accent
                                    : soft,
                                borderRadius: BorderRadius.circular(7),
                                border: Border.all(
                                  color: widget.selectedTable?.id == t.id
                                      ? accent
                                      : border,
                                ),
                              ),
                              child: Text(
                                t.tableNumber,
                                style: GoogleFonts.inter(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: widget.selectedTable?.id == t.id
                                      ? Colors.white
                                      : null,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 5),
                        ],
                      ],
                    ),
            ),
            const SizedBox(height: 6),
          ],

          Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (widget.orderType == PosOrderType.dinein)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: accent.withValues(alpha: 0.35)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.group_outlined, size: 13, color: accent),
                      const SizedBox(width: 4),
                      InkWell(
                        onTap: widget.pax > 1
                            ? () => widget.onPaxChanged(widget.pax - 1)
                            : null,
                        child: const Padding(
                          padding: EdgeInsets.symmetric(horizontal: 4),
                          child: Text(
                            '−',
                            style: TextStyle(fontWeight: FontWeight.w800),
                          ),
                        ),
                      ),
                      Text(
                        '${widget.pax}',
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      InkWell(
                        onTap: widget.pax < 20
                            ? () => widget.onPaxChanged(widget.pax + 1)
                            : null,
                        child: const Padding(
                          padding: EdgeInsets.symmetric(horizontal: 4),
                          child: Text(
                            '+',
                            style: TextStyle(fontWeight: FontWeight.w800),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              InkWell(
                onTap: () => setState(() => _customerOpen = !_customerOpen),
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color:
                        (widget.customerName.isNotEmpty ||
                            widget.orderNote.isNotEmpty)
                        ? accent.withValues(alpha: 0.1)
                        : (isDark ? AppColors.darkCard : AppColors.lightCard),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color:
                          (widget.customerName.isNotEmpty ||
                              widget.orderNote.isNotEmpty)
                          ? accent
                          : border,
                    ),
                  ),
                  child: Text(
                    widget.customerName.isNotEmpty
                        ? '👤 ${widget.customerName}'
                        : '+ Customer / Note',
                    style: GoogleFonts.inter(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color:
                          (widget.customerName.isNotEmpty ||
                              widget.orderNote.isNotEmpty)
                          ? accent
                          : muted,
                    ),
                  ),
                ),
              ),
              // Discount button ONLY shown when company/role allows AND not Quick Bill
              if (_discountAvailableHere)
                InkWell(
                  onTap: () => setState(() {
                    _sheetTab = _sheetTab == _HeaderSheetTab.discount
                        ? _HeaderSheetTab.none
                        : _HeaderSheetTab.discount;
                  }),
                  borderRadius: BorderRadius.circular(8),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: widget.totals.discountAmount > 0
                          ? AppColors.success.withValues(alpha: 0.14)
                          : surface,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: widget.totals.discountAmount > 0
                            ? AppColors.success
                            : border,
                      ),
                    ),
                    child: MoneyText(
                      widget.totals.discountAmount > 0
                          ? '🏷️ −₹${widget.totals.discountAmount.toStringAsFixed(0)} ▾'
                          : '🏷️ Discount ▾',
                      style: GoogleFonts.inter(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: widget.totals.discountAmount > 0
                            ? AppColors.success
                            : null,
                      ),
                    ),
                  ),
                ),
            ],
          ),

          if (_customerOpen) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _custCtrl,
                    textCapitalization: TextCapitalization.sentences,
                    inputFormatters: const [FirstLetterCapsFormatter()],
                    onChanged: widget.onCustomerChanged,
                    style: GoogleFonts.inter(fontSize: 13),
                    decoration: InputDecoration(
                      hintText: 'Customer / Phone',
                      hintStyle: GoogleFonts.inter(fontSize: 13),
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 7,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: TextField(
                    controller: _noteCtrl,
                    textCapitalization: TextCapitalization.sentences,
                    inputFormatters: const [FirstLetterCapsFormatter()],
                    onChanged: widget.onOrderNoteChanged,
                    style: GoogleFonts.inter(fontSize: 13),
                    decoration: InputDecoration(
                      hintText: 'Order note…',
                      hintStyle: GoogleFonts.inter(fontSize: 13),
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 7,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildEmptyCart(bool isDark) {
    final muted = isDark ? AppColors.textWhiteMuted : AppColors.textDarkMuted;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.add_shopping_cart_rounded,
              size: 36,
              color: muted.withValues(alpha: 0.4),
            ),
            const SizedBox(height: 10),
            Text(
              'Start an Order',
              style: GoogleFonts.inter(
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Tap any dish or press / to search and Enter to add.',
              textAlign: TextAlign.center,
              style: GoogleFonts.inter(fontSize: 13.5, color: muted),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDropdownSheet(bool isDark, Color surface, Color border) {
    final accent = isDark ? AppColors.primaryAmber : AppColors.primaryOrange;
    final muted = isDark ? AppColors.textWhiteMuted : AppColors.textDarkMuted;

    return Container(
      constraints: const BoxConstraints(maxHeight: 350),
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: border),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.5 : 0.16),
            blurRadius: 24,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: SingleChildScrollView(
        child: _sheetTab == _HeaderSheetTab.discount && _discountAvailableHere
            ? _buildDiscountSheetContent(isDark, accent, muted, border)
            : _buildOptionsSheetContent(isDark, accent, muted, border),
      ),
    );
  }

  Widget _buildOptionsSheetContent(
    bool isDark,
    Color accent,
    Color muted,
    Color border,
  ) {
    final packAmt = widget.settings.packingCharge > 0
        ? widget.settings.packingCharge.toStringAsFixed(0)
        : '15';
    final svcPct = widget.settings.serviceChargePercent > 0
        ? widget.settings.serviceChargePercent.toStringAsFixed(0)
        : '5';

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'PRINT & ORDER OPTIONS',
              style: GoogleFonts.inter(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.6,
                color: muted,
              ),
            ),
            InkWell(
              onTap: () => setState(() => _sheetTab = _HeaderSheetTab.none),
              child: const Icon(Icons.close_rounded, size: 17),
            ),
          ],
        ),
        const SizedBox(height: 8),
        _OptSwitchRow(
          title: 'Auto-Print Receipt',
          subtitle: 'Prints 80mm bill after payment',
          value: widget.autoPrintBill,
          onChanged: widget.onToggleAutoPrintBill,
        ),
        _OptSwitchRow(
          title: 'Print Kitchen KOT',
          subtitle: 'Send thermal ticket to kitchen printer',
          value: widget.autoPrintKot,
          onChanged: widget.onToggleAutoPrintKot,
        ),
        _OptSwitchRow(
          title: 'Packing Charge (+₹$packAmt)',
          subtitle: 'Add parcel packaging fee',
          value: widget.packingEnabled,
          onChanged: widget.onTogglePacking,
        ),
        _OptSwitchRow(
          title: 'Service Charge (+$svcPct%)',
          subtitle: 'Optional service charge on net bill',
          value: widget.serviceEnabled,
          onChanged: widget.onToggleService,
        ),
        _OptSwitchRow(
          title: 'CGST / SGST & Cash Change',
          subtitle: 'Show tax breakup & cash return helper',
          value: widget.showGstAndCash,
          onChanged: widget.onToggleGstAndCash,
        ),
        const Divider(height: 14),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: widget.cart.isEmpty
                    ? null
                    : () {
                        setState(() => _sheetTab = _HeaderSheetTab.none);
                        widget.onPrintPreBill();
                      },
                icon: const Icon(Icons.print_outlined, size: 15),
                label: const Text('Print Pre-Bill'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: widget.cart.isEmpty
                    ? null
                    : () {
                        setState(() => _sheetTab = _HeaderSheetTab.none);
                        widget.onPreviewSlip();
                      },
                icon: const Icon(Icons.receipt_long_outlined, size: 15),
                label: const Text('Slip Preview'),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildDiscountSheetContent(
    bool isDark,
    Color accent,
    Color muted,
    Color border,
  ) {
    final maxPct = widget.settings.maxDiscountPercent;
    final overLimit =
        widget.totals.effectiveDiscountPercent > maxPct + 0.01 &&
        !widget.discountApproved &&
        widget.settings.managerApproval.discountOverMax;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'DISCOUNT (MAX ${maxPct.toStringAsFixed(0)}%)',
              style: GoogleFonts.inter(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.6,
                color: muted,
              ),
            ),
            InkWell(
              onTap: () => setState(() => _sheetTab = _HeaderSheetTab.none),
              child: const Icon(Icons.close_rounded, size: 17),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            ChoiceChip(
              label: const Text('None'),
              selected: !_customDiscOpen && widget.discountValue == 0,
              onSelected: (_) {
                setState(() => _customDiscOpen = false);
                widget.onSetDiscount(DiscountKind.percent, 0);
              },
            ),
            for (final pct in widget.settings.discountPresets)
              ChoiceChip(
                label: Text('$pct%'),
                selected:
                    !_customDiscOpen &&
                    widget.discountKind == DiscountKind.percent &&
                    widget.discountValue == pct.toDouble(),
                onSelected: (_) {
                  setState(() => _customDiscOpen = false);
                  widget.onSetDiscount(DiscountKind.percent, pct.toDouble());
                },
              ),
            if (widget.settings.allowCustomDiscount)
              ChoiceChip(
                label: const Text('✎ Custom'),
                selected: _customDiscOpen,
                onSelected: (_) => setState(() => _customDiscOpen = true),
              ),
          ],
        ),
        if (_customDiscOpen) ...[
          const SizedBox(height: 8),
          Row(
            children: [
              SegmentedButton<DiscountKind>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: DiscountKind.percent, label: Text('%')),
                  ButtonSegment(value: DiscountKind.flat, label: MoneyText('₹')),
                ],
                selected: {widget.discountKind},
                onSelectionChanged: (s) =>
                    widget.onSetDiscount(s.first, widget.discountValue),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _discCtrl,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    hintText: widget.discountKind == DiscountKind.percent
                        ? 'Discount %'
                        : 'Amount ₹',
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  onChanged: (raw) {
                    final parsed = double.tryParse(raw.trim()) ?? 0;
                    widget.onSetDiscount(
                      widget.discountKind,
                      parsed < 0 ? 0 : parsed,
                    );
                  },
                ),
              ),
            ],
          ),
        ],
        if (overLimit) ...[
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(
              color: AppColors.warning.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.warning_amber_rounded,
                  size: 16,
                  color: AppColors.warning,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Over ${maxPct.toStringAsFixed(0)}% limit — Manager approval needed',
                    style: GoogleFonts.inter(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.warning,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: widget.onRequestDiscountApproval,
                  child: const Text('Approve'),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildFooter(bool isDark, Color surface, Color border) {
    final accent = isDark ? AppColors.primaryAmber : AppColors.primaryOrange;
    final soft = isDark ? AppColors.darkElevated : const Color(0xFFF2EEE8);
    final bottomSafe = MediaQuery.viewPaddingOf(context).bottom;
    final t = widget.totals;

    return Container(
      padding: EdgeInsets.fromLTRB(14, 11, 14, 22 + bottomSafe),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        border: Border(top: BorderSide(color: border)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.3 : 0.06),
            blurRadius: 18,
            offset: const Offset(0, -6),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.cart.any((ci) => ci.isBuffet)) ...[
            ...() {
              final buffetLines = widget.cart.where((ci) => ci.isBuffet);
              final guests = buffetLines.fold<int>(
                0,
                (s, c) => s + c.buffetTotalCovers,
              );
              final freeGuests = buffetLines.fold<int>(
                0,
                (s, c) => s + (c.buffetSelection?.breakdown.freeCovers ?? 0),
              );
              final saved = buffetLines.fold<double>(
                0,
                (s, c) => s + (c.buffetSelection?.breakdown.totalSavings ?? 0),
              );
              final amount = buffetLines.fold<double>(0, (s, c) => s + c.total);
              return [
                _totalLine(
                  freeGuests > 0
                      ? 'Buffet ($guests ${guests == 1 ? 'Guest' : 'Guests'} · $freeGuests Free)'
                      : 'Buffet ($guests ${guests == 1 ? 'Guest' : 'Guests'})',
                  '₹${amount.toStringAsFixed(2)}',
                  isDark,
                  color: accent,
                ),
                if (saved > 0)
                  _totalLine(
                    'Buffet Offer / Comp Saved',
                    '−₹${saved.toStringAsFixed(2)}',
                    isDark,
                    color: AppColors.success,
                  ),
              ];
            }(),
          ],
          _totalLine(
            'Subtotal (${t.itemCount} items)',
            '₹${t.subtotal.toStringAsFixed(2)}',
            isDark,
          ),
          if (t.discountAmount > 0)
            _totalLine(
              'Discount',
              '−₹${t.discountAmount.toStringAsFixed(2)}',
              isDark,
              color: AppColors.success,
            ),
          if (widget.settings.gstType == GstType.regular && t.taxTotal > 0) ...[
            if (widget.showGstAndCash) ...[
              _totalLine(
                widget.settings.pricesIncludeGst ? 'CGST (incl.)' : 'CGST',
                '₹${t.cgst.toStringAsFixed(2)}',
                isDark,
              ),
              _totalLine(
                widget.settings.pricesIncludeGst ? 'SGST (incl.)' : 'SGST',
                '₹${t.sgst.toStringAsFixed(2)}',
                isDark,
              ),
            ] else
              _totalLine(
                widget.settings.pricesIncludeGst
                    ? 'GST included (CGST + SGST)'
                    : 'GST (CGST + SGST)',
                '₹${t.taxTotal.toStringAsFixed(2)}',
                isDark,
              ),
          ],
          if (t.packingCharge > 0)
            _totalLine(
              'Packing Charge',
              '₹${t.packingCharge.toStringAsFixed(2)}',
              isDark,
            ),
          if (t.serviceCharge > 0)
            _totalLine(
              'Service Charge',
              '₹${t.serviceCharge.toStringAsFixed(2)}',
              isDark,
            ),
          const Divider(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Payable Total',
                style: GoogleFonts.inter(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                ),
              ),
              MoneyText(
                '₹${t.total.toStringAsFixed(0)}',
                style: GoogleFonts.jetBrainsMono(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: accent,
                ),
              ),
            ],
          ),
          if (widget.showGstAndCash) ...[
            const SizedBox(height: 8),
            _buildCashHelper(isDark, soft, border, accent, t.total),
          ],
          const SizedBox(height: 10),
          ValueListenableBuilder<String?>(
            valueListenable: widget.processingPayment,
            builder: (context, processing, _) {
              final busy = processing != null;
              final enabledModes = widget.settings.enabledPaymentModes
                  .map((m) => m.toUpperCase())
                  .toList();
              final defaultMode = widget.settings.effectiveDefaultPaymentMode
                  .toUpperCase();
              return Row(
                children: [
                  SizedBox(
                    height: 44,
                    child: OutlinedButton.icon(
                      onPressed: busy ? null : widget.onHoldOrder,
                      icon: const Icon(Icons.pause_rounded, size: 16),
                      label: const Text('Hold'),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(11),
                        ),
                        side: BorderSide(color: border),
                        backgroundColor: soft,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  if (widget.orderType == PosOrderType.dinein) ...[
                    Expanded(
                      flex: 2,
                      child: _payBtn(
                        label: processing == 'KOT'
                            ? 'Sending…'
                            : 'Send KOT (${widget.selectedTable?.tableNumber ?? 'Table'})',
                        icon: Icons.soup_kitchen_rounded,
                        color: accent,
                        busy: busy,
                        loading: processing == 'KOT',
                        onTap: widget.onSendDineInKot,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: _payBtn(
                        label: 'Bill',
                        icon: Icons.payments_rounded,
                        color: const Color(0xFF16A34A),
                        busy: busy,
                        loading: processing == defaultMode,
                        onTap: () => widget.onPay(
                          defaultMode,
                          defaultMode == 'CASH' ? _cashTendered : null,
                        ),
                      ),
                    ),
                  ] else ...[
                    for (var i = 0; i < enabledModes.length; i++) ...[
                      if (i > 0) const SizedBox(width: 6),
                      Expanded(child: _modePayBtn(enabledModes[i], processing)),
                    ],
                  ],
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildCashHelper(
    bool isDark,
    Color soft,
    Color border,
    Color accent,
    double total,
  ) {
    final suggestions = quickCashSuggestions(total).take(3).toList();
    final tendered = _cashTendered;
    final diff = tendered == null ? 0.0 : tendered - total;
    final hasInput = _cashCtrl.text.trim().isNotEmpty && tendered != null;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: soft,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: border),
      ),
      child: Row(
        children: [
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final amt in suggestions) ...[
                    InkWell(
                      onTap: () => setState(() => _cashCtrl.text = '$amt'),
                      borderRadius: BorderRadius.circular(7),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: tendered == amt
                              ? accent
                              : (isDark ? AppColors.darkSurface : Colors.white),
                          borderRadius: BorderRadius.circular(7),
                          border: Border.all(
                            color: tendered == amt ? accent : border,
                          ),
                        ),
                        child: MoneyText(
                          amt == total.ceil() ? 'Exact ₹$amt' : '₹$amt',
                          style: GoogleFonts.inter(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: tendered == amt ? Colors.white : null,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                  ],
                  SizedBox(
                    width: 84,
                    height: 32,
                    child: TextField(
                      controller: _cashCtrl,
                      onChanged: (_) => setState(() {}),
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      style: GoogleFonts.jetBrainsMono(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                      decoration: InputDecoration(
                        hintText: 'Cash ₹',
                        hintStyle: GoogleFonts.inter(fontSize: 12.5),
                        isDense: true,
                        filled: true,
                        fillColor: isDark
                            ? AppColors.darkSurface
                            : Colors.white,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 5,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(7),
                          borderSide: BorderSide(color: border),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
            decoration: BoxDecoration(
              color:
                  (!hasInput || diff >= 0 ? AppColors.success : AppColors.error)
                      .withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(7),
            ),
            child: MoneyText(
              !hasInput
                  ? 'Change ₹0'
                  : (diff >= 0
                        ? 'Return ₹${diff.toStringAsFixed(0)}'
                        : 'Short ₹${diff.abs().toStringAsFixed(0)}'),
              style: GoogleFonts.inter(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                color: !hasInput || diff >= 0
                    ? AppColors.success
                    : AppColors.error,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _totalLine(String label, String val, bool isDark, {Color? color}) {
    final c =
        color ?? (isDark ? AppColors.textWhiteMuted : AppColors.textDarkMuted);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1.5),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.inter(
                fontSize: 13.5,
                fontWeight: color != null ? FontWeight.w600 : FontWeight.w500,
                color: c,
              ),
            ),
          ),
          const SizedBox(width: 8),
          MoneyText(
            val,
            style: GoogleFonts.jetBrainsMono(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              color: color ?? (isDark ? Colors.white : AppColors.textDark),
            ),
          ),
        ],
      ),
    );
  }

  Widget _modePayBtn(String mode, String? processing) {
    final (label, icon, color) = switch (mode) {
      'UPI' => ('UPI', Icons.qr_code_rounded, const Color(0xFF2563EB)),
      'CARD' => ('Card', Icons.credit_card_rounded, const Color(0xFFD97706)),
      _ => ('Cash', Icons.payments_rounded, const Color(0xFF16A34A)),
    };
    return _payBtn(
      label: label,
      icon: icon,
      color: color,
      busy: processing != null,
      loading: processing == mode,
      onTap: () => widget.onPay(mode, mode == 'CASH' ? _cashTendered : null),
    );
  }

  Widget _payBtn({
    required String label,
    required IconData icon,
    required Color color,
    required bool busy,
    required bool loading,
    required VoidCallback onTap,
  }) {
    return SizedBox(
      height: 44,
      child: ElevatedButton.icon(
        onPressed: busy ? null : onTap,
        icon: loading
            ? const SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.white,
                ),
              )
            : Icon(icon, size: 15),
        label: MoneyText(
          loading ? 'Saving…' : label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: GoogleFonts.inter(fontSize: 13.5, fontWeight: FontWeight.w800),
        ),
        style: ElevatedButton.styleFrom(
          backgroundColor: color,
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 6),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(11),
          ),
        ),
      ),
    );
  }
}

class _OrderTypeTab extends StatelessWidget {
  const _OrderTypeTab({
    required this.label,
    required this.icon,
    required this.selected,
    required this.isDark,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final bool isDark;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final surface = isDark ? AppColors.darkSurface : Colors.white;
    final muted = isDark ? AppColors.textWhiteMuted : AppColors.textDarkMuted;

    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(7),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 4),
          decoration: BoxDecoration(
            color: selected ? surface : Colors.transparent,
            borderRadius: BorderRadius.circular(7),
            boxShadow: selected
                ? [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.06),
                      blurRadius: 3,
                    ),
                  ]
                : null,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 13,
                color: selected
                    ? (isDark
                          ? AppColors.primaryAmber
                          : AppColors.primaryOrange)
                    : muted,
              ),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: selected
                        ? (isDark ? Colors.white : AppColors.textDark)
                        : muted,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _OptSwitchRow extends StatelessWidget {
  const _OptSwitchRow({
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                MoneyText(
                  title,
                  style: GoogleFonts.inter(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  subtitle,
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    color: Theme.of(context).brightness == Brightness.dark
                        ? AppColors.textWhiteMuted
                        : AppColors.textDarkMuted,
                  ),
                ),
              ],
            ),
          ),
          Switch(
            value: value,
            onChanged: onChanged,
            activeThumbColor: AppColors.success,
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
        ],
      ),
    );
  }
}
