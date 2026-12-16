/// The main-system order screen from the preview: menu on the left, the
/// ticket on the right.
library;

import 'package:flutter/material.dart';

import '../../../core/utils/first_letter_caps_formatter.dart';
import '../../../models/counter_billing.dart';
import '../../../models/models.dart';
import '../../pos/widgets/menu_timing_chip.dart';
import 'counter_style.dart';
import 'menu_highlight.dart';
import 'menu_tile.dart';
import 'table_panel.dart' show TableSeatBanner;
import 'tables_style.dart';
import 'waiter_picker_dialog.dart';
import '../../../models/gst_rule.dart';
import 'package:cafe/core/widgets/money_text.dart';

class CounterMenu extends StatelessWidget {
  const CounterMenu({
    super.key,
    required this.searchController,
    required this.searchFocus,
    required this.onSearchChanged,
    required this.onSearchSubmitted,
    required this.onBack,
    required this.categories,
    required this.category,
    required this.onCategory,
    required this.items,
    required this.quantityOf,
    required this.onAdd,
    required this.tileWrapper,
    this.buffetBanner,
    this.categoryColors = const {},
    this.highlight,
    this.onSearchKey,
    this.isItemClosed,
    this.closedLabelOf,
    this.isEntryClosed,
    this.closedEntryLabelOf,
    this.onClosedTap,
  });

  final TextEditingController searchController;
  final FocusNode searchFocus;
  final VoidCallback onSearchChanged;
  final VoidCallback onSearchSubmitted;
  final VoidCallback onBack;
  final List<String> categories;
  final String? category;
  final ValueChanged<String?> onCategory;
  final List<(Item, ItemVariant?)> items;
  final int Function(Item item, ItemVariant? variant) quantityOf;
  final void Function(Item item, ItemVariant? variant) onAdd;

  /// Lets the screen mark items outside their menu timing.
  final Widget Function(Item item, Widget tile) tileWrapper;
  final Widget? buffetBanner;
  final Map<String, Color> categoryColors;
  final bool Function(Item item)? isItemClosed;
  final String? Function(Item item)? closedLabelOf;
  final bool Function(Item item, ItemVariant? variant)? isEntryClosed;
  final String? Function(Item item, ItemVariant? variant)? closedEntryLabelOf;
  final void Function(Item item, ItemVariant? variant)? onClosedTap;

  /// Marks the dish Enter will add.
  final MenuHighlight? highlight;

  /// Sees the keys of the search box first (arrows choose a dish).
  final FocusOnKeyEventCallback? onSearchKey;

  @override
  Widget build(BuildContext context) {
    final s = CounterStyle(context);
    final searching = searchController.text.trim().isNotEmpty;
    final highlighted = highlight?.indexIn(items) ?? -1;
    final line = Border(bottom: BorderSide(color: s.border));
    OutlineInputBorder field(Color color) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide(color: color, width: 1.5),
    );
    return Material(
      color: s.surface,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(border: line),
            child: Row(
              children: [
                Tooltip(
                  message: 'Back (Esc)',
                  child: OutlinedButton(
                    onPressed: onBack,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: s.ink,
                      side: BorderSide(color: s.borderStrong, width: 1.5),
                      minimumSize: const Size(0, 44),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.arrow_back_rounded, size: 17),
                        const SizedBox(width: 6),
                        Text(
                          'Back',
                          style: s.body(14, weight: FontWeight.w700),
                        ),
                        const SizedBox(width: 8),
                        const KeyCap('Esc'),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Focus(
                    canRequestFocus: false,
                    skipTraversal: true,
                    onKeyEvent: onSearchKey,
                    child: TextField(
                      controller: searchController,
                      focusNode: searchFocus,
                      textCapitalization: TextCapitalization.sentences,
                      inputFormatters: const [FirstLetterCapsFormatter()],
                      onChanged: (_) => onSearchChanged(),
                      // Keeps the cursor in the box after Enter.
                      onEditingComplete: () {},
                      onSubmitted: (_) => onSearchSubmitted(),
                      style: s.body(14),
                      decoration: InputDecoration(
                        hintText:
                            'Search item…  ( / )   Arrows = choose, Enter = add',
                        hintStyle: s.body(14, color: s.subtle),
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 13,
                        ),
                        enabledBorder: field(s.borderStrong),
                        focusedBorder: field(CounterStyle.brand),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            decoration: BoxDecoration(border: line),
            child: Row(
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final c in [null, ...categories])
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: CounterChip(
                              label: c ?? 'All',
                              selected: !searching && category == c,
                              leading: c != null && categoryColors[c] != null
                                  ? Container(
                                      width: 8,
                                      height: 8,
                                      decoration: BoxDecoration(
                                        color: categoryColors[c],
                                        shape: BoxShape.circle,
                                      ),
                                    )
                                  : null,
                              onTap: () => onCategory(c),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (buffetBanner != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
              child: buffetBanner!,
            ),
          Expanded(
            child: items.isEmpty
                ? Center(
                    child: Text(
                      'No items match.',
                      style: s.body(14, color: s.subtle),
                    ),
                  )
                : LayoutBuilder(
                    builder: (context, box) {
                      final columns = (box.maxWidth / 200).floor().clamp(2, 6);
                      highlight?.setGrid(
                        columns: columns,
                        tileHeight: 86,
                        spacing: 10,
                        topPadding: 14,
                      );
                      return GridView.builder(
                        controller: highlight?.scroll,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 14,
                        ),
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: columns,
                          mainAxisExtent: 86,
                          crossAxisSpacing: 10,
                          mainAxisSpacing: 10,
                        ),
                        itemCount: items.length,
                        itemBuilder: (context, i) {
                          final (item, variant) = items[i];
                          return KeyedSubtree(
                            key: ValueKey('${item.id}_${variant?.id ?? ''}'),
                            child: tileWrapper(
                              item,
                              _tile(s, item, variant, i == highlighted),
                            ),
                          );
                        },
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _tile(
    CounterStyle s,
    Item item,
    ItemVariant? variant,
    bool highlighted,
  ) {
    final quantity = quantityOf(item, variant);
    final closed =
        isEntryClosed?.call(item, variant) ?? isItemClosed?.call(item) ?? false;
    final closedLabel = closed
        ? (closedEntryLabelOf?.call(item, variant) ?? closedLabelOf?.call(item))
        : null;
    final type = variant?.foodType ?? item.foodType;
    final mark = switch (type) {
      'egg' => s.warning,
      'non-veg' => s.danger,
      _ => s.success,
    };
    return Opacity(
      opacity: closed ? 0.78 : 1.0,
      child: Material(
        color: closed
            ? s.danger.withValues(alpha: 0.08)
            : (highlighted ? s.brandSoft : s.surface),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: highlighted
              ? const BorderSide(color: CounterStyle.brand, width: 3)
              : BorderSide(
                  color: closed ? s.danger.withValues(alpha: 0.55) : s.border,
                  width: 1.5,
                ),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          // Clicking a dish must not take the cursor away from the search box.
          canRequestFocus: false,
          onTap: closed
              ? () => onClosedTap?.call(item, variant)
              : () => onAdd(item, variant),
          child: Stack(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 12,
                          height: 12,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            border: Border.all(color: mark, width: 1.5),
                            borderRadius: BorderRadius.circular(2),
                          ),
                          child: CircleAvatar(
                            radius: 2.5,
                            backgroundColor: mark,
                          ),
                        ),
                        if (closed) ...[
                          const SizedBox(width: 6),
                          Expanded(
                            child: Align(
                              alignment: Alignment.centerRight,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 5,
                                  vertical: 1.5,
                                ),
                                decoration: BoxDecoration(
                                  color: s.danger,
                                  borderRadius: BorderRadius.circular(5),
                                ),
                                child: Text(
                                  closedLabel == null || closedLabel.isEmpty
                                      ? 'CLOSED'
                                      : 'CLOSED · ${closedLabel.toUpperCase()}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: s.body(
                                    9,
                                    weight: FontWeight.w800,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      MenuTile.nameOf(item, variant),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: s
                          .body(
                            14,
                            weight: FontWeight.w700,
                            color: closed ? s.muted : null,
                          )
                          .copyWith(
                            decoration: closed
                                ? TextDecoration.lineThrough
                                : null,
                          ),
                    ),
                    const Spacer(),
                    Row(
                      children: [
                        Expanded(
                          child: MoneyText(
                            rupees(item.effectiveRateFor(variant)),
                            style: s.mono(
                              13,
                              color: highlighted && !closed
                                  ? s.brandInk
                                  : s.muted,
                            ),
                          ),
                        ),
                        if (highlighted && !closed) const KeyCap('Enter'),
                        if (closed)
                          Icon(
                            Icons.lock_outline_rounded,
                            size: 15,
                            color: s.danger,
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              if (quantity > 0 && !closed)
                Positioned(
                  top: 8,
                  right: 8,
                  child: Container(
                    constraints: const BoxConstraints(minWidth: 24),
                    height: 24,
                    alignment: Alignment.center,
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    decoration: BoxDecoration(
                      color: CounterStyle.brand,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      '$quantity',
                      style: s.body(
                        13,
                        weight: FontWeight.w800,
                        color: Colors.white,
                      ),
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

class CounterTicket extends StatelessWidget {
  const CounterTicket({
    super.key,
    required this.title,
    required this.isNewCover,
    required this.waiterName,
    required this.waiterColor,
    required this.canChangeWaiter,
    required this.onChangeWaiter,
    required this.pax,
    required this.onChangePax,
    required this.cart,
    required this.sent,
    required this.sentTotal,
    this.gst = const GstRule(),
    required this.editingSent,
    required this.editedSentQty,
    required this.diff,
    required this.saving,
    required this.onChangeQty,
    required this.onEditSent,
    required this.onChangeSentQty,
    required this.onSend,
    required this.onBill,
    this.billPrintsOnly = false,
    this.seatingCapacity,
    this.otherSeatedGuests = 0,
    this.hasPaxChange = false,
    this.outOfTimeItemIds = const {},
    this.closedItemIds = const {},
  });

  final String title;
  final bool isNewCover;
  final String? waiterName;
  final Color waiterColor;
  final bool canChangeWaiter;
  final VoidCallback onChangeWaiter;
  final int pax;

  /// Null hides the Guests row (the restaurant does not ask).
  final ValueChanged<int>? onChangePax;
  final List<CartItem> cart;
  final List<CoverLine> sent;

  /// Saved bill amount of this cover (tax included).
  final double sentTotal;
  final GstRule gst;
  final bool editingSent;
  final Map<String, int> editedSentQty;
  final SentItemDiff diff;
  final bool saving;
  final void Function(CartItem item, int qty) onChangeQty;

  /// Null when sent items cannot be edited.
  final VoidCallback? onEditSent;
  final void Function(CoverLine line, int qty) onChangeSentQty;
  final VoidCallback onSend;

  /// Null hides the Bill button.
  final VoidCallback? onBill;

  /// The user cannot settle, so the Bill button says Print.
  final bool billPrintsOnly;
  final int? seatingCapacity;
  final int otherSeatedGuests;
  final bool hasPaxChange;
  final Set<String> outOfTimeItemIds;
  final Set<String> closedItemIds;

  int _targetOf(CoverLine l) =>
      (editedSentQty[l.mergeKey] ?? l.qty).clamp(0, 999);

  /// The cover's total including unsaved changes, tax included.
  double get _total {
    final edits = sent.fold<double>(0, (a, l) {
      final change = (_targetOf(l) - l.qty) * l.rate;
      final tax = gst.taxOn(change, l.gstRate, taxable: l.isTaxable);
      return a + gst.payable(change, tax);
    });
    final added = cart.fold<double>(0, (a, ci) {
      final tax = gst.taxOn(
        ci.total,
        ci.variant?.gstRate ?? ci.item.gstRate,
        taxable: ci.item.isTaxable,
      );
      return a + gst.payable(ci.total, tax);
    });
    return sentTotal + edits + added;
  }

  @override
  Widget build(BuildContext context) {
    final s = CounterStyle(context);
    final hasEdits = diff.hasChanges;
    final hasNew = cart.isNotEmpty;
    final canSave = hasEdits || hasNew || hasPaxChange;
    final showBill =
        onBill != null && !isNewCover && sent.isNotEmpty && !canSave;
    // Buffet-only additions are saved, never sent to the kitchen.
    final buffetNew = hasNew && cart.every((ci) => ci.isBuffet);
    final isBuffetCover =
        cart.any((ci) => ci.isBuffet) || sent.any((l) => l.isBuffet);
    final sendLabel = buffetNew
        ? (hasEdits ? 'Save changes' : 'Save')
        : hasEdits && hasNew
        ? 'Save & send KOT'
        : (hasEdits || hasPaxChange)
        ? 'Save changes'
        : 'Send KOT';
    final totalSeated = otherSeatedGuests + pax;
    final safeSeats = seatingCapacity == null
        ? null
        : (seatingCapacity! < 1 ? 1 : seatingCapacity!);
    final overSeats = safeSeats != null && totalSeated > safeSeats;
    final (badge, badgeBg, badgeFg) = editingSent
        ? ('Editing', s.warningBg, s.warning)
        : isNewCover
        ? ('New cover', s.successBg, s.success)
        : ('Adding items', s.infoBg, s.info);

    return Material(
      color: s.tint,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            decoration: BoxDecoration(
              color: s.surface,
              border: Border(bottom: BorderSide(color: s.border)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(title, style: s.head(20)),
                    if (isBuffetCover) const BuffetTag(size: 22),
                    CounterBadge(badge, background: badgeBg, color: badgeFg),
                    if (safeSeats != null)
                      CounterBadge(
                        overSeats
                            ? '🪑 $totalSeated/$safeSeats seats'
                            : '🪑 $safeSeats seats',
                        background: overSeats ? s.warningBg : s.soft,
                        color: overSeats ? s.warning : s.muted,
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                WaiterBannerRow(
                  waiterName: waiterName,
                  waiterColor: waiterColor,
                  canChange: canChangeWaiter && !saving,
                  onChange: onChangeWaiter,
                ),
                if (onChangePax != null) ...[
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Text('Guests', style: s.body(13, color: s.muted)),
                      const SizedBox(width: 10),
                      _Stepper(
                        value: pax,
                        label: 'guests',
                        onLess: saving || pax <= 1
                            ? null
                            : () => onChangePax!(pax - 1),
                        onMore: saving || pax >= 20
                            ? null
                            : () => onChangePax!(pax + 1),
                      ),
                      if (seatingCapacity == null || otherSeatedGuests > 0) ...[
                        const SizedBox(width: 10),
                        Flexible(
                          child: Text(
                            seatingCapacity == null
                                ? 'optional'
                                : '+ $otherSeatedGuests on other cover${otherSeatedGuests == 1 ? '' : 's'}',
                            overflow: TextOverflow.ellipsis,
                            style: s.body(12, color: s.muted),
                          ),
                        ),
                      ],
                    ],
                  ),
                  if (safeSeats != null) ...[
                    const SizedBox(height: 10),
                    TableSeatBanner(
                      seats: safeSeats,
                      seatedGuests: totalSeated,
                      otherSeatedGuests: otherSeatedGuests,
                      note: overSeats
                          ? 'More guests than seats — still allowed to save.'
                          : null,
                    ),
                  ],
                ],
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              children: [
                if (sent.isNotEmpty) ...[
                  _group(
                    s,
                    'Already sent to kitchen',
                    action: !editingSent && onEditSent != null
                        ? TextButton(
                            onPressed: saving ? null : onEditSent,
                            child: Text(
                              '✎ Edit sent',
                              style: s.body(
                                12,
                                weight: FontWeight.w700,
                                color: CounterStyle.brand,
                              ),
                            ),
                          )
                        : null,
                  ),
                  for (final l in sent) _sentLine(s, l),
                  if (hasNew)
                    _group(
                      s,
                      buffetNew
                          ? 'New — will be saved'
                          : 'New — will go in next KOT',
                    ),
                ],
                for (final ci in cart) _cartLine(s, ci),
                if (sent.isEmpty && cart.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 50),
                    child: Text(
                      'Tap items on the left.\nOne tap = one quantity.',
                      textAlign: TextAlign.center,
                      style: s.body(14, color: s.subtle),
                    ),
                  ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            decoration: BoxDecoration(
              color: s.surface,
              border: Border(top: BorderSide(color: s.border)),
            ),
            child: Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      isNewCover ? 'Total' : 'Cover total',
                      style: s.head(18),
                    ),
                    MoneyText(rupees(_total), style: s.mono(18)),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    if (showBill) ...[
                      Expanded(
                        flex: 2,
                        child: TablesButton(
                          label: billPrintsOnly
                              ? 'Print this cover'
                              : 'Bill this cover',
                          height: 52,
                          onPressed: saving ? null : onBill,
                          background: s.surface,
                          foreground: s.ink,
                          border: s.borderStrong,
                        ),
                      ),
                      const SizedBox(width: 8),
                    ],
                    Expanded(
                      flex: 3,
                      child: TablesButton(
                        label: sendLabel,
                        height: 52,
                        busy: saving,
                        onPressed: canSave ? onSend : null,
                        background: CounterStyle.brand,
                        foreground: Colors.white,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _group(CounterStyle s, String text, {Widget? action}) => Padding(
    padding: const EdgeInsets.only(top: 10, bottom: 2),
    child: Row(
      children: [
        Expanded(
          child: Text(
            text.toUpperCase(),
            style: s.body(11, weight: FontWeight.w800, color: s.subtle),
          ),
        ),
        ?action,
      ],
    ),
  );

  Widget _line(CounterStyle s, List<Widget> children) => Container(
    padding: const EdgeInsets.symmetric(vertical: 9),
    decoration: BoxDecoration(
      border: Border(bottom: BorderSide(color: s.borderStrong, width: 0.5)),
    ),
    child: Row(children: children),
  );

  Widget _amount(CounterStyle s, double value) => SizedBox(
    width: 70,
    child: MoneyText(rupees(value), textAlign: TextAlign.right, style: s.mono(13)),
  );

  Widget _cartLine(CounterStyle s, CartItem ci) => _line(s, [
    Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(ci.itemName, style: s.body(14, weight: FontWeight.w600)),
              if (ci.isBuffet) ...[
                CounterBadge(
                  'BUFFET',
                  background: s.brandSoft,
                  color: CounterStyle.brand,
                ),
                if (ci.buffetSelection != null &&
                    ci.buffetSelection!.breakdown.groupFreeAdults > 0)
                  CounterBadge(
                    ci.buffetSelection!.session.groupOfferLabel.toUpperCase(),
                    background: s.successBg,
                    color: s.success,
                  ),
              ],
              if (outOfTimeItemIds.contains(ci.item.id))
                const OutOfTimeBadge(compact: true),
              if (!ci.isBuffet &&
                  (closedItemIds.contains(ci.item.id) ||
                      closedItemIds.contains(
                        '${ci.item.id}|${ci.variant?.id ?? ''}',
                      )))
                CounterBadge(
                  'CLOSED',
                  background: s.danger.withValues(alpha: 0.14),
                  color: s.danger,
                ),
            ],
          ),
          if (ci.isBuffet)
            MoneyText(
              ci.buffetSelection != null &&
                      !ci.buffetSelection!.breakdown.isSimpleAdultOnly
                  ? '${ci.buffetTotalCovers} covers · ${ci.buffetSelection!.breakdown.receiptSummary(session: ci.buffetSelection!.session, compReason: ci.buffetSelection!.compReason)}'
                  : '${rupees(ci.rate)} / guest · ${ci.qty} guest${ci.qty == 1 ? '' : 's'}',
              style: s.body(11.5, color: s.muted),
            ),
        ],
      ),
    ),
    _Stepper(
      value:
          ci.buffetSelection != null &&
              !ci.buffetSelection!.breakdown.isSimpleAdultOnly
          ? ci.buffetSelection!.primaryStepAdults
          : ci.qty,
      label: ci.itemName,
      onLess: saving
          ? null
          : () => onChangeQty(
              ci,
              (ci.buffetSelection?.primaryStepAdults ?? ci.qty) - 1,
            ),
      onMore:
          saving ||
              (!ci.isBuffet &&
                  (closedItemIds.contains(ci.item.id) ||
                      closedItemIds.contains(
                        '${ci.item.id}|${ci.variant?.id ?? ''}',
                      )))
          ? null
          : () => onChangeQty(
              ci,
              (ci.buffetSelection?.primaryStepAdults ?? ci.qty) + 1,
            ),
    ),
    _amount(s, ci.total),
  ]);

  Widget _sentLine(CounterStyle s, CoverLine l) {
    final target = _targetOf(l);
    final change = target - l.qty;
    return _line(s, [
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              l.name,
              style: s
                  .body(
                    14,
                    weight: FontWeight.w600,
                    color: target == 0 ? s.danger : s.muted,
                  )
                  .copyWith(
                    decoration: target == 0 ? TextDecoration.lineThrough : null,
                  ),
            ),
            if (change != 0)
              Text(
                target == 0
                    ? 'remove · was ${l.qty}'
                    : '${change < 0 ? '−' : '+'}${change.abs()} · was ${l.qty}',
                style: s.body(
                  11,
                  weight: FontWeight.w700,
                  color: change < 0 ? s.danger : s.success,
                ),
              ),
          ],
        ),
      ),
      if (editingSent)
        _Stepper(
          value: target,
          label: l.name,
          onLess: saving || target <= 0
              ? null
              : () => onChangeSentQty(l, target - 1),
          onMore: saving ? null : () => onChangeSentQty(l, target + 1),
        )
      else
        Text('× ${l.qty}', style: s.mono(13, color: s.muted)),
      _amount(s, target * l.rate),
    ]);
  }
}

/// The preview's pill: − value +
class _Stepper extends StatelessWidget {
  const _Stepper({
    required this.value,
    required this.label,
    required this.onLess,
    required this.onMore,
  });

  final int value;
  final String label;
  final VoidCallback? onLess;
  final VoidCallback? onMore;

  @override
  Widget build(BuildContext context) {
    final s = CounterStyle(context);
    Widget button(String sign, String tip, VoidCallback? onTap) => Tooltip(
      message: tip,
      child: InkWell(
        canRequestFocus: false,
        onTap: onTap,
        child: SizedBox(
          width: 30,
          height: 28,
          child: Center(
            child: Text(
              sign,
              style: s.body(
                16,
                weight: FontWeight.w700,
                color: onTap == null ? s.subtle : s.ink,
              ),
            ),
          ),
        ),
      ),
    );
    return Material(
      color: s.surface,
      clipBehavior: Clip.antiAlias,
      shape: StadiumBorder(side: BorderSide(color: s.borderStrong, width: 1.5)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          button('−', 'Less $label', onLess),
          SizedBox(
            width: 28,
            child: Text(
              '$value',
              textAlign: TextAlign.center,
              style: s.mono(14),
            ),
          ),
          button('+', 'More $label', onMore),
        ],
      ),
    );
  }
}
