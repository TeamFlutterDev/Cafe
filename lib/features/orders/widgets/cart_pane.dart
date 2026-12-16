import 'package:cafe/features/orders/widgets/table_panel.dart'
    show TableSeatBanner;
import 'package:cafe/features/orders/widgets/tables_style.dart';
import 'package:cafe/features/orders/widgets/waiter_picker_dialog.dart';
import 'package:cafe/features/pos/widgets/menu_timing_chip.dart';
import 'package:cafe/models/counter_billing.dart';
import 'package:cafe/models/models.dart';
import 'package:cafe/models/waiter.dart';
import 'package:flutter/material.dart';
import '../../../models/gst_rule.dart';
import 'package:cafe/core/widgets/money_text.dart';

/// The always-visible cart: unsent items, what the kitchen has, and totals.
class CartPane extends StatelessWidget {
  const CartPane({
    super.key,
    required this.title,
    required this.cart,
    required this.sent,
    required this.sentTotal,
    this.gst = const GstRule(),
    required this.saving,
    required this.onChangeQty,
    required this.onClear,
    required this.onSend,
    required this.onSendAndBill,
    this.billPrintsOnly = false,
    this.onClose,
    this.showWaiterControls = false,
    this.waiterName,
    this.waiterColor = kNoWaiterColor,
    this.canChangeWaiter = true,
    this.onChangeWaiter,
    this.showPaxControl = false,
    this.pax = 1,
    this.seatingCapacity,
    this.otherSeatedGuests = 0,
    this.hasPaxChange = false,
    this.onChangePax,
    this.editingSent = false,
    this.canEditSent = true,
    this.onToggleEditSent,
    this.editedSentQty = const {},
    this.onChangeSentQty,
    this.sentDiff,
    this.outOfTimeItemIds = const {},
    this.closedItemIds = const {},
  });

  final String title;
  final List<CartItem> cart;
  final List<CoverLine> sent;

  /// Open bill amount already saved for this cover (tax included).
  final double sentTotal;
  final bool saving;
  final void Function(CartItem item, int qty) onChangeQty;
  final VoidCallback onClear;
  final VoidCallback onSend;

  /// Null hides the Bill button.
  final VoidCallback? onSendAndBill;

  /// The user cannot settle, so the Bill button says Print.
  final bool billPrintsOnly;

  /// Set when shown as a bottom sheet on narrow screens.
  final VoidCallback? onClose;
  final bool showWaiterControls;
  final String? waiterName;
  final Color waiterColor;
  final bool canChangeWaiter;
  final VoidCallback? onChangeWaiter;
  final bool showPaxControl;
  final int pax;
  final int? seatingCapacity;
  final int otherSeatedGuests;
  final bool hasPaxChange;
  final ValueChanged<int>? onChangePax;
  final bool editingSent;
  final bool canEditSent;
  final VoidCallback? onToggleEditSent;
  final Map<String, int> editedSentQty;
  final void Function(CoverLine line, int qty)? onChangeSentQty;
  final SentItemDiff? sentDiff;
  final Set<String> outOfTimeItemIds;
  final Set<String> closedItemIds;
  final GstRule gst;

  /// Same tax rule the backend applies when saving the order.
  static double taxOf(
    Iterable<CartItem> cart, [
    GstRule gst = const GstRule(),
  ]) => cart.fold(
    0,
    (a, ci) =>
        a +
        gst.taxOn(
          ci.total,
          ci.variant?.gstRate ?? ci.item.gstRate,
          taxable: ci.item.isTaxable,
        ),
  );

  /// Live sent total reflecting any pending [editedSentQty] adjustments.
  static double effectiveSentTotal({
    required List<CoverLine> sent,
    required double sentTotal,
    required Map<String, int> editedSentQty,
    SentItemDiff? sentDiff,
  }) {
    if (sentDiff == null || !sentDiff.hasChanges || sent.isEmpty) {
      return sentTotal;
    }
    final origSub = sent.fold<double>(0, (a, l) => a + l.amount);
    if (origSub <= 0) return sentTotal;
    final newSub = sent.fold<double>(
      0,
      (a, l) => a + (editedSentQty[l.mergeKey] ?? l.qty).clamp(0, 999) * l.rate,
    );
    return sentTotal * (newSub / origSub);
  }

  @override
  Widget build(BuildContext context) {
    final s = TablesStyle(context);
    final count = cart.fold<int>(0, (a, ci) => a + ci.qty);
    final subtotal = cart.fold<double>(0, (a, ci) => a + ci.total);
    final tax = taxOf(cart, gst);
    final displaySentTotal = effectiveSentTotal(
      sent: sent,
      sentTotal: sentTotal,
      editedSentQty: editedSentQty,
      sentDiff: sentDiff,
    );

    return Material(
      color: s.panel,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 14, 12, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Badge(
                      isLabelVisible: count > 0,
                      label: Text('$count'),
                      backgroundColor: TablesStyle.brand,
                      child: Container(
                        padding: const EdgeInsets.all(9),
                        decoration: BoxDecoration(
                          color: s.brandSoft,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(
                          Icons.shopping_cart_outlined,
                          color: TablesStyle.brand,
                          size: 22,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Text(
                                'Cart',
                                style: s.text(18, weight: FontWeight.w800),
                              ),
                              if (cart.any((ci) => ci.isBuffet) ||
                                  sent.any((l) => l.isBuffet)) ...[
                                const SizedBox(width: 8),
                                const BuffetTag(size: 20),
                              ],
                            ],
                          ),
                          Text(
                            seatingCapacity == null
                                ? title
                                : '$title · 🪑 $seatingCapacity seats',
                            style: s.text(13, color: s.mute),
                          ),
                        ],
                      ),
                    ),
                    if (onClose != null)
                      IconButton(
                        onPressed: onClose,
                        tooltip: 'Close cart',
                        icon: const Icon(Icons.close_rounded),
                      ),
                  ],
                ),
                if (showWaiterControls) ...[
                  const SizedBox(height: 10),
                  WaiterBannerRow(
                    waiterName: waiterName,
                    waiterColor: waiterColor,
                    canChange: canChangeWaiter && !saving,
                    onChange: onChangeWaiter,
                  ),
                ],
                if (showPaxControl && onChangePax != null) ...[
                  const SizedBox(height: 8),
                  _paxRow(s),
                ],
              ],
            ),
          ),
          Divider(height: 1, color: s.line),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
              children: [
                Row(
                  children: [
                    Expanded(child: _label(s, 'In cart — not sent yet')),
                    if (cart.isNotEmpty)
                      TextButton(
                        onPressed: saving ? null : onClear,
                        child: Text(
                          'Clear',
                          style: s.text(
                            12,
                            weight: FontWeight.w700,
                            color: s.occupied,
                          ),
                        ),
                      ),
                  ],
                ),
                if (cart.isEmpty)
                  Container(
                    margin: const EdgeInsets.only(top: 8),
                    padding: const EdgeInsets.all(24),
                    decoration: BoxDecoration(
                      border: Border.all(color: s.line),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Text(
                      'Cart is empty.\nTap dishes to add them.',
                      textAlign: TextAlign.center,
                      style: s.text(13, color: s.mute),
                    ),
                  ),
                for (final ci in cart) _cartLine(s, ci),
                if (sent.isNotEmpty) ...[
                  Padding(
                    padding: const EdgeInsets.only(top: 16, bottom: 4),
                    child: Row(
                      children: [
                        Expanded(child: _label(s, 'Already sent to kitchen')),
                        if (onToggleEditSent != null && canEditSent)
                          TextButton.icon(
                            onPressed: saving ? null : onToggleEditSent,
                            style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              foregroundColor: editingSent
                                  ? TablesStyle.brand
                                  : s.ink,
                            ),
                            icon: Icon(
                              editingSent
                                  ? Icons.check_rounded
                                  : Icons.edit_outlined,
                              size: 15,
                            ),
                            label: Text(
                              editingSent ? 'Done' : 'Edit sent',
                              style: s.text(12, weight: FontWeight.w700),
                            ),
                          ),
                      ],
                    ),
                  ),
                  for (final l in sent) _sentRow(s, l),
                ],
              ],
            ),
          ),
          Divider(height: 1, color: s.line),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (sentTotal > 0 || displaySentTotal > 0)
                    _total(s, 'Already sent', displaySentTotal),
                  _total(s, 'New items', subtotal),
                  if (tax > 0)
                    _total(
                      s,
                      gst.taxIsIncluded
                          ? 'GST included in new items'
                          : 'GST on new items',
                      tax,
                    ),
                  _total(
                    s,
                    'Total',
                    displaySentTotal + gst.payable(subtotal, tax),
                    big: true,
                  ),
                  const SizedBox(height: 10),
                  _primaryActionButton(s, count),
                  if (onSendAndBill != null) ...[
                    const SizedBox(height: 8),
                    TablesButton(
                      label:
                          cart.isEmpty &&
                              !(sentDiff?.hasChanges ?? false) &&
                              !hasPaxChange
                          ? (billPrintsOnly
                                ? 'Print this cover'
                                : 'Bill this cover')
                          : (billPrintsOnly
                                ? 'Save & go to print'
                                : 'Save & go to bill'),
                      onPressed:
                          saving ||
                              (cart.isEmpty &&
                                  sent.isEmpty &&
                                  !(sentDiff?.hasChanges ?? false))
                          ? null
                          : onSendAndBill,
                      background: s.soft,
                      foreground: s.ink,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _label(TablesStyle s, String text) => Text(
    text,
    style: s.text(12, weight: FontWeight.w700, color: s.mute),
  );

  Widget _total(TablesStyle s, String label, double value, {bool big = false}) {
    final style = big
        ? s.text(19, weight: FontWeight.w800)
        : s.text(13, color: s.mute);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Expanded(child: Text(label, style: style)),
          MoneyText(rupees(value), style: style),
        ],
      ),
    );
  }

  Widget _cartLine(TablesStyle s, CartItem ci) {
    final isClosed =
        !ci.isBuffet &&
        (closedItemIds.contains(ci.item.id) ||
            closedItemIds.contains('${ci.item.id}|${ci.variant?.id ?? ''}'));
    Widget step(IconData icon, String tip, int qty, {bool disabled = false}) =>
        IconButton(
          onPressed: saving || disabled ? null : () => onChangeQty(ci, qty),
          tooltip: tip,
          icon: Icon(icon, size: 18),
          visualDensity: VisualDensity.compact,
        );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      ci.itemName,
                      style: s.text(14, weight: FontWeight.w600),
                    ),
                    if (ci.isBuffet) ...[
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: s.brandSoft,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          'BUFFET',
                          style: s.text(
                            10,
                            weight: FontWeight.w800,
                            color: TablesStyle.brand,
                          ),
                        ),
                      ),
                      if (ci.buffetSelection != null &&
                          ci.buffetSelection!.breakdown.groupFreeAdults > 0)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: s.free.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            ci.buffetSelection!.session.groupOfferLabel
                                .toUpperCase(),
                            style: s.text(
                              10,
                              weight: FontWeight.w800,
                              color: s.free,
                            ),
                          ),
                        ),
                    ],
                    if (outOfTimeItemIds.contains(ci.item.id))
                      const OutOfTimeBadge(compact: true),
                    if (isClosed)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: s.occupied.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          'CLOSED',
                          style: s.text(
                            10,
                            weight: FontWeight.w800,
                            color: s.occupied,
                          ),
                        ),
                      ),
                  ],
                ),
                MoneyText(
                  ci.isBuffet
                      ? (ci.buffetSelection != null &&
                                !ci.buffetSelection!.breakdown.isSimpleAdultOnly
                            ? '${ci.buffetTotalCovers} covers · ${ci.buffetSelection!.breakdown.receiptSummary(session: ci.buffetSelection!.session, compReason: ci.buffetSelection!.compReason)}'
                            : '${rupees(ci.rate)} / guest · ${ci.qty} guest${ci.qty == 1 ? '' : 's'}')
                      : '${rupees(ci.rate)} each',
                  style: s.text(12, color: s.mute),
                ),
              ],
            ),
          ),
          Container(
            decoration: BoxDecoration(
              color: s.soft,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: [
                step(
                  Icons.remove_rounded,
                  'Less',
                  (ci.buffetSelection?.primaryStepAdults ?? ci.qty) - 1,
                ),
                Text(
                  ci.buffetSelection != null &&
                          !ci.buffetSelection!.breakdown.isSimpleAdultOnly
                      ? ci.buffetSelection!.primaryStepLabel
                      : '${ci.qty}',
                  style: s.text(14, weight: FontWeight.w800),
                ),
                step(
                  Icons.add_rounded,
                  isClosed ? 'Closed in session' : 'More',
                  (ci.buffetSelection?.primaryStepAdults ?? ci.qty) + 1,
                  disabled: isClosed,
                ),
              ],
            ),
          ),
          SizedBox(
            width: 62,
            child: MoneyText(
              rupees(ci.total),
              textAlign: TextAlign.right,
              style: s.text(14, weight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }

  Widget _paxRow(TablesStyle s) {
    final safeSeats = seatingCapacity == null
        ? null
        : (seatingCapacity! < 1 ? 1 : seatingCapacity!);
    final totalSeated = otherSeatedGuests + pax;
    final over = safeSeats != null && totalSeated > safeSeats;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: s.soft,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: s.line),
          ),
          child: Row(
            children: [
              Icon(Icons.group_outlined, size: 16, color: s.mute),
              const SizedBox(width: 6),
              Text(
                'Guests',
                style: s.text(12.5, color: s.mute, weight: FontWeight.w600),
              ),
              if (otherSeatedGuests > 0) ...[
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    '+ $otherSeatedGuests on other cover${otherSeatedGuests == 1 ? '' : 's'}',
                    overflow: TextOverflow.ellipsis,
                    style: s.text(11.5, color: s.mute),
                  ),
                ),
              ],
              const Spacer(),
              IconButton(
                onPressed: saving || pax <= 1
                    ? null
                    : () => onChangePax!(pax - 1),
                icon: const Icon(Icons.remove_rounded, size: 16),
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
              ),
              SizedBox(
                width: 24,
                child: Text(
                  '$pax',
                  textAlign: TextAlign.center,
                  style: s.text(13.5, weight: FontWeight.w800),
                ),
              ),
              IconButton(
                onPressed: saving || pax >= 20
                    ? null
                    : () => onChangePax!(pax + 1),
                icon: const Icon(Icons.add_rounded, size: 16),
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
              ),
            ],
          ),
        ),
        if (safeSeats != null) ...[
          const SizedBox(height: 8),
          TableSeatBanner(
            seats: safeSeats,
            seatedGuests: totalSeated,
            otherSeatedGuests: otherSeatedGuests,
            note: over
                ? 'More guests than seats — still allowed to save.'
                : null,
          ),
        ],
      ],
    );
  }

  Widget _sentRow(TablesStyle s, CoverLine l) {
    final targetQty = (editedSentQty[l.mergeKey] ?? l.qty).clamp(0, 999);
    final diff = targetQty - l.qty;
    if (!editingSent || onChangeSentQty == null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            Expanded(
              child: Text(
                l.name,
                style: s
                    .text(13, color: s.mute)
                    .copyWith(
                      decoration: targetQty == 0
                          ? TextDecoration.lineThrough
                          : null,
                    ),
              ),
            ),
            Text(
              diff == 0 ? '× ${l.qty}' : '× $targetQty (was ${l.qty})',
              style: s.text(
                13,
                color: diff < 0 ? s.occupied : (diff > 0 ? s.free : s.mute),
                weight: diff == 0 ? FontWeight.w500 : FontWeight.w700,
              ),
            ),
            SizedBox(
              width: 70,
              child: MoneyText(
                rupees(targetQty * l.rate),
                textAlign: TextAlign.right,
                style: s.text(13, color: s.mute),
              ),
            ),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l.name,
                  style: s
                      .text(
                        13,
                        weight: FontWeight.w600,
                        color: targetQty == 0 ? s.occupied : s.ink,
                      )
                      .copyWith(
                        decoration: targetQty == 0
                            ? TextDecoration.lineThrough
                            : null,
                      ),
                ),
                MoneyText(
                  diff == 0
                      ? '${rupees(l.rate)} each'
                      : (targetQty == 0
                            ? 'Removed (−${l.qty})'
                            : 'Was ${l.qty} → $targetQty'),
                  style: s.text(
                    11.5,
                    color: diff < 0 ? s.occupied : (diff > 0 ? s.free : s.mute),
                    weight: diff == 0 ? FontWeight.w500 : FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          Container(
            decoration: BoxDecoration(
              color: s.soft,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  onPressed: saving || targetQty <= 0
                      ? null
                      : () => onChangeSentQty!(l, targetQty - 1),
                  icon: const Icon(Icons.remove_rounded, size: 16),
                  tooltip: 'Reduce qty',
                  visualDensity: VisualDensity.compact,
                ),
                Text(
                  '$targetQty',
                  style: s.text(13.5, weight: FontWeight.w800),
                ),
                IconButton(
                  onPressed: saving
                      ? null
                      : () => onChangeSentQty!(l, targetQty + 1),
                  icon: const Icon(Icons.add_rounded, size: 16),
                  tooltip: 'Increase qty',
                  visualDensity: VisualDensity.compact,
                ),
                IconButton(
                  onPressed: saving || targetQty <= 0
                      ? null
                      : () => onChangeSentQty!(l, 0),
                  icon: Icon(
                    Icons.delete_outline_rounded,
                    size: 16,
                    color: targetQty > 0 ? s.occupied : s.mute,
                  ),
                  tooltip: 'Remove item',
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _primaryActionButton(TablesStyle s, int count) {
    final hasSentEdits = sentDiff?.hasChanges ?? false;
    final hasCancels = sentDiff?.requiresCancelReason ?? false;

    String label;
    if (hasSentEdits && count > 0) {
      label = hasCancels
          ? 'Save edits & Send KOT · $count'
          : 'Save & Send KOT · $count';
    } else if (hasSentEdits) {
      label = hasCancels ? 'Send Cancel KOT & update' : 'Save sent edits';
    } else if (count > 0 && cart.every((ci) => ci.isBuffet)) {
      label = 'Save';
    } else if (count > 0) {
      label = 'Send KOT · $count item${count == 1 ? '' : 's'}';
    } else if (hasPaxChange) {
      label = 'Save changes';
    } else {
      label = 'Send KOT';
    }

    return TablesButton(
      label: label,
      onPressed: (cart.isEmpty && !hasSentEdits && !hasPaxChange)
          ? null
          : onSend,
      busy: saving,
      background: hasCancels && count == 0 ? s.occupied : TablesStyle.brand,
      foreground: Colors.white,
      height: 52,
    );
  }
}
