import 'package:cafe/core/backend/backend.dart';
import 'package:cafe/core/services/local_parser_service.dart';
import 'package:cafe/core/utils/api_helper.dart';
import 'package:cafe/core/utils/first_letter_caps_formatter.dart';
import 'package:cafe/core/widgets/network_error_view.dart';
import 'package:cafe/features/orders/widgets/cancel_reason_dialog.dart';
import 'package:cafe/features/orders/widgets/cart_pane.dart';
import 'package:cafe/features/orders/widgets/menu_highlight.dart';
import 'package:cafe/features/orders/widgets/menu_tile.dart';
import 'package:cafe/features/orders/widgets/tables_style.dart';
import 'package:cafe/features/orders/widgets/waiter_picker_dialog.dart';
import 'package:cafe/models/buffet_session.dart';
import 'package:cafe/models/company_settings.dart';
import 'package:cafe/models/counter_billing.dart';
import 'package:cafe/models/master_lists.dart';
import 'package:cafe/models/models.dart';
import 'package:cafe/models/session_item_closure.dart';
import 'package:cafe/features/pos/widgets/buffet_option_widgets.dart';
import 'package:cafe/features/pos/widgets/menu_timing_chip.dart';
import 'package:cafe/features/printing/kot_routing.dart';
import 'package:cafe/features/printing/print_coordinator.dart';
import 'package:cafe/features/printing/receipt_layouts.dart';
import 'package:cafe/models/waiter.dart';
import 'package:cafe/providers/providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:speech_to_text/speech_to_text.dart';
import '../../core/access/access_guard.dart';
import '../../core/widgets/window_class.dart';
import 'widgets/counter_order_view.dart';
import 'widgets/counter_style.dart';
import '../../models/gst_rule.dart';

/// What the order page saved before it closed.
typedef OrderResult = ({
  String sessionId,
  String coverId,
  bool bill,
  List<(String, int)> sent,
  String? cancelKotNumber,

  /// Only buffet lines were saved: no KOT is sent for these.
  bool buffetOnly,

  /// Kitchen slips to print once the order screen has closed (the Tables
  /// screen prints them and shows the result).
  List<KotPrintRequest> prints,
});

/// Full-screen order taking: categories, menu and cart side by side.
///
/// A new cover is only written to the database when its first KOT is sent, so
/// leaving with an empty cart leaves nothing behind.
class OrderComposerScreen extends ConsumerStatefulWidget {
  const OrderComposerScreen({
    super.key,
    required this.companyId,
    required this.table,
    required this.coverNumber,
    required this.coverLabel,
    this.coverId,
    this.newCoverSessionId,
    this.sessionId,
    this.sent = const [],
    this.sentTotal = 0,
    this.isMainSystem = false,
    this.initialWaiter,
    this.waiters = const [],
    this.canChangeWaiter = true,
    this.initialPax = 1,
    this.otherSeatedGuests = 0,
    this.rawSent = const [],
    this.startInEditSent = false,
    this.canEditSent = true,
    this.canBill = true,
    this.billPrintsOnly = false,
    this.askPax = false,
    this.cancelReasons = kDefaultCancelReasons,
    this.gst = const GstRule(),
  });

  final String companyId;
  final CafeTable table;

  /// How the shop's GST settings price the lines.
  final GstRule gst;
  final int coverNumber;
  final String coverLabel;

  /// Existing cover, or null for a new one.
  final String? coverId;

  /// Set for an additional cover on an already-open table.
  final String? newCoverSessionId;

  /// Open session of the table, if any.
  final String? sessionId;
  final List<CoverLine> sent;
  final double sentTotal;
  final bool isMainSystem;
  final UserProfile? initialWaiter;
  final List<UserProfile> waiters;
  final bool canChangeWaiter;
  final int initialPax;
  final int otherSeatedGuests;
  final List<CoverLine> rawSent;
  final bool startInEditSent;
  final bool canEditSent;

  /// False hides the Bill button.
  final bool canBill;

  /// The user cannot settle, so the Bill buttons say Print.
  final bool billPrintsOnly;
  final bool askPax;
  final List<String> cancelReasons;

  @override
  ConsumerState<OrderComposerScreen> createState() =>
      _OrderComposerScreenState();
}

class _OrderComposerScreenState extends ConsumerState<OrderComposerScreen> {
  final _search = TextEditingController();
  final _searchFocus = FocusNode();
  late final _highlight = MenuHighlight(_search);
  bool _searchReady = false;
  final _speech = SpeechToText();
  final _parser = LocalParserService();

  String? _category;
  bool _saving = false;
  bool _changingWaiter = false;
  bool _leaving = false;
  late bool _cartOpen = widget.startInEditSent && widget.sent.isNotEmpty;
  bool _listening = false;
  String _heard = '';

  /// Cover row created for this order whose KOT has not been saved yet.
  String? _createdCoverId;
  late UserProfile? _waiter = widget.initialWaiter;
  late int _pax = widget.initialPax < 1 ? 1 : widget.initialPax;
  late bool _editingSent =
      widget.startInEditSent && widget.sent.isNotEmpty && widget.canEditSent;
  final Map<String, int> _editedSentQty = {};

  // Memoized flattened menu & category counts so tapping a dish doesn't
  // re-flatten and re-filter 400+ items/variants on every cart update.
  List<Item>? _cachedMenuItems;
  List<ItemCategory>? _cachedMasterCategories;
  List<String>? _cachedCatNames;
  Map<String, Color>? _cachedCatColors;
  List<(Item, ItemVariant?)>? _cachedAllEntries;
  Map<String?, int>? _cachedCatCounts;
  String? _cachedVisibleKey;
  List<(Item, ItemVariant?)>? _cachedVisibleEntries;

  SentItemDiff get _sentDiff => diffSentLines(widget.sent, _editedSentQty);

  bool get _hasPaxChange => widget.coverId != null && _pax != widget.initialPax;

  String get _tableId => widget.table.sessionHostTableId;

  @override
  void dispose() {
    _highlight.dispose();
    _search.dispose();
    _searchFocus.dispose();
    _speech.cancel();
    super.dispose();
  }

  Future<void> _send({required bool bill}) async {
    if (_saving || _leaving) return;
    final cart = ref.read(cartProvider(_tableId));
    final diff = _sentDiff;

    setState(() => _saving = true);
    try {
      if (cart.isEmpty && !diff.hasChanges) {
        // Nothing new: either save a guest-count change or go straight to bill.
        final coverId = widget.coverId;
        final sessionId = widget.sessionId;
        if ((bill || _hasPaxChange) && coverId != null && sessionId != null) {
          if (_hasPaxChange) {
            if (bill) {
              try {
                await safeApiCall(
                  () => Backend.updateCoverPax(coverId, _pax),
                  timeout: const Duration(seconds: 10),
                );
              } catch (_) {}
            } else {
              await safeApiCall(
                () => Backend.updateCoverPax(coverId, _pax),
                timeout: const Duration(seconds: 10),
              );
            }
          }
          if (!mounted) return;
          Navigator.of(context).pop<OrderResult>((
            sessionId: sessionId,
            coverId: coverId,
            bill: bill,
            sent: const [],
            cancelKotNumber: null,
            buffetOnly: false,
            prints: const [],
          ));
        }
        return;
      }

      final user = ref.read(authStateProvider).value;
      if (user == null) return;

      if (cart.isNotEmpty) {
        if (!await ensureAccess(context, 'tab.kot') || !mounted) return;
      }
      if (diff.requiresCancelReason) {
        final key = widget.table.hasPrintedBill
            ? 'tab.cancelPrinted'
            : 'tab.cancelItem';
        if (!await ensureAccess(context, key) || !mounted) return;
      }

      String? cancelReason;
      if (diff.requiresCancelReason) {
        cancelReason = await CancelReasonDialog.show(
          context,
          cancelledLines: diff.cancelledLines,
          reasons: widget.cancelReasons,
        );
        if (cancelReason == null || !mounted) return;
      }

      final sent = [for (final ci in cart) (ci.itemName, ci.qty)];
      // Buffet orders are saved, not sent to the kitchen: no KOT slip.
      final buffetOnly = cart.isNotEmpty && cart.every((ci) => ci.isBuffet);
      String? cancelKotNumber;
      final prints = <KotPrintRequest>[];
      final menu =
          ref.read(allItemsProvider(widget.companyId)).value ?? const [];
      final waiterName = widget.isMainSystem
          ? _waiter?.fullName
          : user.fullName;
      KotPrintRequest slip(
        String number, {
        required List<KotPrintItem> items,
        bool isCancel = false,
        String? reason,
      }) => KotPrintRequest(
        kotNumber: number,
        time: DateTime.now(),
        items: items,
        tableLabel: widget.table.displayTableName,
        coverLabel: widget.coverLabel,
        waiterName: waiterName,
        isCancel: isCancel,
        cancelReason: reason,
        editedBy: user.fullName,
      );
      KotPrintItem lineItem(CoverLine line, int qty) {
        final item = menu.where((i) => i.id == line.itemId).firstOrNull;
        return KotPrintItem(
          name: line.name,
          kitchenName: item?.kitchenName,
          qty: qty,
          categoryKey: categoryRouteKey(item?.sectionLabel),
        );
      }

      var resolvedSessionId = widget.sessionId ?? widget.newCoverSessionId;
      var coverId = widget.coverId ?? _createdCoverId;

      if (diff.hasChanges && coverId != null && resolvedSessionId != null) {
        final rawSource = widget.rawSent.isNotEmpty
            ? widget.rawSent
            : widget.sent;
        final editRes = await safeApiCall(
          () => Backend.saveSentItemEdits(
            companyId: user.companyId,
            sessionId: resolvedSessionId!,
            coverId: coverId!,
            editedBy: user.id,
            originalRawLines: rawSource,
            targetQtyByMergeKey: _editedSentQty,
            cancelReason: cancelReason,
            waiterId: widget.isMainSystem ? _waiter?.id : user.id,
          ),
          timeout: const Duration(seconds: 25),
        );
        cancelKotNumber = editRes.cancelKotNumber;
        if (editRes.cancelKotNumber != null) {
          prints.add(
            slip(
              editRes.cancelKotNumber!,
              isCancel: true,
              reason: cancelReason,
              items: [
                for (final c in diff.cancelledLines)
                  lineItem(c.line, c.cancelledQty),
              ],
            ),
          );
        }
        if (editRes.addKotNumber != null) {
          prints.add(
            slip(
              editRes.addKotNumber!,
              items: [
                for (final a in diff.addedLines) lineItem(a.line, a.addedQty),
              ],
            ),
          );
        }
      }

      if (cart.isNotEmpty) {
        final newSession = widget.newCoverSessionId;
        if (coverId == null && newSession != null) {
          final data = await safeApiCall(
            () => Backend.createCover(
              sessionId: newSession,
              companyId: widget.companyId,
              coverNumber: widget.coverNumber,
              pax: _pax,
            ),
            timeout: const Duration(seconds: 15),
          );
          coverId = _createdCoverId = data['id'] as String;
        }
        final result = await safeApiCall(
          () => Backend.saveOrderWithKot(
            companyId: user.companyId,
            tableId: _tableId,
            openedBy: user.id,
            cart: cart,
            coverId: coverId,
            waiterId: widget.isMainSystem ? _waiter?.id : user.id,
            waiterName: widget.isMainSystem ? _waiter?.fullName : user.fullName,
            enteredBy: user.id,
            pax: _pax,
            tableName: widget.table.displayTableName,
          ),
          timeout: const Duration(seconds: 25),
        );
        resolvedSessionId = result.sessionId;
        coverId = result.coverId;
        _createdCoverId = null;
        if (result.kotNumber != null && !buffetOnly) {
          prints.add(
            slip(
              result.kotNumber!,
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
        ref.read(cartProvider(_tableId).notifier).clear();
      }

      if (coverId != null && _pax != widget.initialPax) {
        final paxCoverId = coverId;
        try {
          await safeApiCall(
            () => Backend.updateCoverPax(paxCoverId, _pax),
            timeout: const Duration(seconds: 10),
          );
        } catch (_) {}
      }

      if (!mounted) return;
      Navigator.of(context).pop<OrderResult>((
        sessionId: resolvedSessionId ?? '',
        coverId: coverId ?? '',
        bill: bill,
        sent: sent,
        cancelKotNumber: cancelKotNumber,
        buffetOnly: buffetOnly,
        prints: prints,
      ));
    } catch (e, st) {
      debugPrint('SAVE_ORDER_ERROR: $e\n$st');
      if (!mounted) return;
      AppFeedback.error(context, e, onRetry: () => _send(bill: bill));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _leave() async {
    if (_saving || _leaving) return;
    if (_cartOpen && !context.isWideWindow) {
      setState(() => _cartOpen = false);
      return;
    }
    if (ref.read(cartProvider(_tableId)).isNotEmpty) {
      AppFeedback.warn(context, 'Send or clear the new items first');
      return;
    }
    final orphan = _createdCoverId;
    if (orphan != null) {
      setState(() => _leaving = true);
      try {
        await safeApiCall(
          () => Backend.deleteCover(orphan),
          timeout: const Duration(seconds: 5),
        );
      } catch (e) {
        // Harmless if it stays: covers without orders are never shown.
        debugPrint('Could not remove empty cover: $e');
      } finally {
        if (mounted) setState(() => _leaving = false);
      }
    }
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _toggleVoice() async {
    if (_listening) {
      await _speech.stop();
      if (!mounted) return;
      setState(() => _listening = false);
      _addSpokenOrder(_heard);
      return;
    }
    final ready = await _speech.initialize();
    if (!mounted) return;
    if (!ready) {
      AppFeedback.warn(context, 'Voice ordering is not available here');
      return;
    }
    _heard = '';
    await _speech.listen(onResult: (r) => _heard = r.recognizedWords);
    if (mounted) setState(() => _listening = true);
  }

  void _addSpokenOrder(String text) {
    if (text.isEmpty) return;
    final items = ref.read(allItemsProvider(widget.companyId)).value ?? [];
    final orders = _parser.parseOrder(text, items);
    final cart = ref.read(cartProvider(_tableId).notifier);
    var added = 0;
    for (final order in orders) {
      final name = (order['item'] as String).toLowerCase().trim();
      final qty = (order['qty'] as num).toInt();
      final match = _findItem(items, name);
      if (match == null) continue;
      for (var i = 0; i < qty; i++) {
        cart.addItem(match.$1, match.$2);
      }
      added++;
    }
    if (added > 0) AppFeedback.success(context, 'Added $added items to cart');
  }

  /// Exact item or variant name first, then a contains match.
  (Item, ItemVariant?)? _findItem(List<Item> items, String name) {
    for (final item in items) {
      if (item.itemName.toLowerCase().trim() == name) return (item, null);
      for (final v in item.hasVariants ? item.variants : <ItemVariant>[]) {
        final variant = v.variantName.toLowerCase().trim();
        final full = '${item.itemName} ${v.variantName}'.toLowerCase().trim();
        if (variant == name || full == name) return (item, v);
      }
    }
    for (final item in items) {
      final itemName = item.itemName.toLowerCase();
      if (itemName.contains(name) || name.contains(itemName)) {
        return (item, null);
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final s = TablesStyle(context);
    final cart = ref.watch(cartProvider(_tableId));
    final items = ref.watch(allItemsProvider(widget.companyId));

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.slash):
              _searchFocus.requestFocus,
          const SingleActivator(LogicalKeyboardKey.escape): _leave,
          const SingleActivator(LogicalKeyboardKey.enter, control: true): () =>
              _send(bill: false),
          const SingleActivator(LogicalKeyboardKey.enter, meta: true): () =>
              _send(bill: false),
        },
        child: Focus(
          autofocus: true,
          child: Scaffold(
            backgroundColor: s.bg,
            body: SafeArea(
              child: items.when(
                data: (list) => _layout(s, list, cart),
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (e, _) => NetworkErrorView(
                  error: e,
                  onRetry: () {
                    ref.invalidate(itemGroupsProvider(widget.companyId));
                    ref.invalidate(allItemsProvider(widget.companyId));
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _layout(TablesStyle s, List<Item> items, List<CartItem> cart) {
    final timing = watchMenuTiming(ref, widget.companyId);
    final masterCategories =
        ref.watch(itemCategoriesProvider(widget.companyId)).value ??
        const <ItemCategory>[];

    if (!identical(items, _cachedMenuItems) ||
        !identical(masterCategories, _cachedMasterCategories)) {
      _cachedMenuItems = items;
      _cachedMasterCategories = masterCategories;
      final orderedCats = orderMenuCategories(
        masterCategories: masterCategories,
        items: [
          for (final i in items)
            (categoryId: i.categoryId, sectionLabel: i.sectionLabel),
        ],
      );
      _cachedCatNames = orderedCats.names;
      _cachedCatColors = {
        for (final e in orderedCats.colors.entries)
          if (parseMasterHexColor(e.value) != null)
            e.key: Color(parseMasterHexColor(e.value)!),
      };
      final masterById = {for (final c in masterCategories) c.id: c};
      final masterByKey = {
        for (final c in masterCategories) c.name.trim().toLowerCase(): c,
      };
      String? categoryOf(Item item) {
        final master =
            (item.categoryId != null ? masterById[item.categoryId!] : null) ??
            (item.sectionLabel != null
                ? masterByKey[item.sectionLabel!.trim().toLowerCase()]
                : null);
        if (master != null) return master.name;
        final label = item.sectionLabel?.trim();
        return (label == null || label.isEmpty) ? null : label;
      }

      // Each variant is its own tile.
      final all = <(Item, ItemVariant?)>[
        for (final item in items)
          if (!item.hasVariants || item.variants.isEmpty)
            (item, null)
          else
            for (final v in item.variants) (item, v),
      ];
      final counts = <String?, int>{null: all.length};
      for (final (item, _) in all) {
        final label = categoryOf(item);
        if (label != null) counts[label] = (counts[label] ?? 0) + 1;
      }
      _cachedAllEntries = all;
      _cachedCatCounts = counts;
      _cachedVisibleKey = null;
    }

    final categories = _cachedCatNames!;
    final categoryColors = _cachedCatColors!;
    final all = _cachedAllEntries!;
    final counts = _cachedCatCounts!;
    final query = _search.text.trim().toLowerCase();
    final activeTimingIds = timing.isConfigured
        ? timing.timing.activeAt(timing.now).map((s) => s.id).join(',')
        : '';
    final visibleKey =
        '$query|$_category|${timing.isConfigured}|${timing.isShowingAll}|'
        '${timing.pickedSessionId}|$activeTimingIds';

    final List<(Item, ItemVariant?)> visible;
    if (_cachedVisibleKey == visibleKey && _cachedVisibleEntries != null) {
      visible = _cachedVisibleEntries!;
    } else {
      final masterById = {for (final c in masterCategories) c.id: c};
      final masterByKey = {
        for (final c in masterCategories) c.name.trim().toLowerCase(): c,
      };
      String? categoryOf(Item item) {
        final master =
            (item.categoryId != null ? masterById[item.categoryId!] : null) ??
            (item.sectionLabel != null
                ? masterByKey[item.sectionLabel!.trim().toLowerCase()]
                : null);
        if (master != null) return master.name;
        final label = item.sectionLabel?.trim();
        return (label == null || label.isEmpty) ? null : label;
      }

      visible = all.where((e) {
        final (item, variant) = e;
        // A search looks in every category.
        if (query.isEmpty && _category != null) {
          final itemCat = categoryOf(item);
          if (itemCat?.toLowerCase() != _category!.toLowerCase()) {
            return false;
          }
        }
        // Menu timings: list only the running timing's items plus all-day
        // items; search still finds everything.
        if (query.isEmpty && !timing.showsInGrid(item.id)) return false;
        return query.isEmpty ||
            item.itemName.toLowerCase().contains(query) ||
            (variant?.variantName.toLowerCase().contains(query) ?? false);
      }).toList();
      _cachedVisibleKey = visibleKey;
      _cachedVisibleEntries = visible;
    }

    return LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth >= 840;
        if (wide && widget.isMainSystem) {
          return _counterLayout(
            box.maxWidth,
            categories,
            visible,
            cart,
            timing,
            categoryColors: categoryColors,
          );
        }
        final menu = _menu(s, visible, cart, timing);
        if (wide) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                width: box.maxWidth < 1100 ? 130 : 170,
                color: s.panel,
                child: ListView(
                  padding: const EdgeInsets.all(10),
                  children: [
                    for (final c in [null, ...categories])
                      _categoryRow(
                        s,
                        c,
                        counts[c] ?? 0,
                        swatchColor: c != null ? categoryColors[c] : null,
                      ),
                  ],
                ),
              ),
              VerticalDivider(width: 1, color: s.line),
              Expanded(child: menu),
              VerticalDivider(width: 1, color: s.line),
              SizedBox(
                width: box.maxWidth < 1100 ? 330 : 380,
                child: _cartPane(cart),
              ),
            ],
          );
        }

        final liveSentTotal = CartPane.effectiveSentTotal(
          sent: widget.sent,
          sentTotal: widget.sentTotal,
          editedSentQty: _editedSentQty,
          sentDiff: _sentDiff,
        );
        final total =
            liveSentTotal +
            widget.gst.payable(
              cart.fold<double>(0, (a, ci) => a + ci.total),
              CartPane.taxOf(cart, widget.gst),
            );
        final count = cart.fold<int>(0, (a, ci) => a + ci.qty);
        return Stack(
          children: [
            Column(
              children: [
                SizedBox(
                  height: 56,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    children: [
                      for (final c in [null, ...categories])
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            avatar: c != null && categoryColors[c] != null
                                ? Container(
                                    width: 8,
                                    height: 8,
                                    decoration: BoxDecoration(
                                      color: categoryColors[c],
                                      shape: BoxShape.circle,
                                    ),
                                  )
                                : null,
                            label: Text(c ?? 'All'),
                            selected: _category == c,
                            onSelected: (_) => setState(() => _category = c),
                          ),
                        ),
                    ],
                  ),
                ),
                Expanded(child: menu),
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: TablesButton(
                    label:
                        'Cart${count > 0 ? ' · $count item${count == 1 ? '' : 's'}' : ''}'
                        '   ${rupees(total)}  ›',
                    onPressed: () => setState(() => _cartOpen = true),
                    background: TablesStyle.brand,
                    foreground: Colors.white,
                    height: 54,
                  ),
                ),
              ],
            ),
            if (_cartOpen) ...[
              Positioned.fill(
                child: GestureDetector(
                  onTap: () => setState(() => _cartOpen = false),
                  child: const ColoredBox(color: Colors.black38),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: box.maxHeight * 0.85,
                child: _cartPane(
                  cart,
                  onClose: () => setState(() => _cartOpen = false),
                ),
              ),
            ],
          ],
        );
      },
    );
  }

  /// The main-system screen of the locked preview.
  Widget? _buildBuffetBanner(List<CartItem> cart, {bool compact = false}) {
    final company = ref.watch(companyProvider(widget.companyId)).value;
    if (!(company?.hasBuffetMaster ?? false)) return null;
    final sessions =
        ref.watch(buffetSessionsProvider(widget.companyId)).value ??
        const <BuffetSession>[];
    final now = ref.watch(menuClockProvider).value ?? DateTime.now();
    final settings =
        ref.watch(companySettingsProvider(widget.companyId)).value ??
        CompanySettings.defaultsFor(
          widget.companyId,
          companyCode: company?.companyCode,
          hasGst: company?.hasGst ?? true,
        );
    return BuffetOptionBanner(
      sessions: sessions,
      now: now,
      cart: cart,
      compact: compact,
      onTap: () async {
        if (_saving) return;
        final res = await showBuffetGuestPicker(
          context,
          sessions: sessions,
          now: now,
          settings: settings,
          currentCart: cart,
          initialGuests: _pax,
        );
        if (res == null || !mounted) return;
        ref.read(cartProvider(_tableId).notifier).setBuffetSelection(res);
        final covers = res.breakdown.totalCovers;
        if (covers > _pax) {
          setState(() => _pax = covers);
        }
      },
    );
  }

  void _showClosedToast(
    Item item,
    SessionClosureIndex closures, {
    ItemVariant? variant,
  }) {
    final c = closures.closureForItem(item.id, variantId: variant?.id);
    final sess = closures.closedSessionNameFor(
      item.id,
      variantId: variant?.id,
    );
    final reason = c?.reason;
    final name = (variant != null && !variant.isDefaultName)
        ? variant.variantName
        : item.itemName;
    final msg = [
      '$name is closed',
      if (sess != null && sess.isNotEmpty) 'for $sess session',
      if (reason != null && reason.isNotEmpty) '($reason)',
    ].join(' ');
    AppFeedback.toastError(context, msg);
  }

  Widget _counterLayout(
    double width,
    List<String> categories,
    List<(Item, ItemVariant?)> visible,
    List<CartItem> cart,
    MenuTimingView timing, {
    Map<String, Color> categoryColors = const {},
  }) {
    _focusSearchOnce();
    final s = CounterStyle(context);
    final notifier = ref.read(cartProvider(_tableId).notifier);
    final waiter = _waiter;
    final timing = watchMenuTiming(ref, widget.companyId);
    final closures = watchSessionClosures(ref, widget.companyId);
    _highlight.isClosed = (item, [variant]) =>
        closures.isItemClosed(item.id, variantId: variant?.id);
    final outOfTimeIds = {
      for (final ci in cart)
        if (timing.isOutOfTime(ci.item.id)) ci.item.id,
    };
    final closedItemIds = {
      for (final ci in cart)
        if (!ci.isBuffet &&
            closures.isItemClosed(ci.item.id, variantId: ci.variant?.id))
          '${ci.item.id}|${ci.variant?.id ?? ''}',
    };
    final cartQtyByKey = <String, int>{};
    for (final ci in cart) {
      final k = '${ci.item.id}_${ci.variant?.id ?? ''}';
      cartQtyByKey[k] = (cartQtyByKey[k] ?? 0) + ci.qty;
    }
    return Column(
      children: [
        CounterAppBar(
          userName: ref.watch(authStateProvider).value?.fullName ?? '',
          trailing: timing.isConfigured
              ? MenuTimingChip(companyId: widget.companyId)
              : null,
        ),
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: CounterMenu(
                  searchController: _search,
                  searchFocus: _searchFocus,
                  onSearchChanged: () => setState(_highlight.reset),
                  onSearchSubmitted: () => _addHighlighted(visible, closures),
                  highlight: _highlight,
                  onSearchKey: (_, event) => _onSearchKey(event, visible),
                  onBack: _leave,
                  categories: categories,
                  category: _category,
                  categoryColors: categoryColors,
                  onCategory: (c) => setState(() {
                    _category = c;
                    _search.clear();
                  }),
                  items: visible,
                  quantityOf: (item, variant) =>
                      cartQtyByKey['${item.id}_${variant?.id ?? ''}'] ?? 0,
                  onAdd: (item, variant) {
                    if (_saving) return;
                    if (closures.isItemClosed(
                      item.id,
                      variantId: variant?.id,
                    )) {
                      _showClosedToast(item, closures, variant: variant);
                      return;
                    }
                    notifier.addItem(item, variant);
                  },
                  isEntryClosed: (item, variant) =>
                      closures.isItemClosed(item.id, variantId: variant?.id),
                  closedEntryLabelOf: (item, variant) =>
                      closures.closedSessionNameFor(
                        item.id,
                        variantId: variant?.id,
                      ),
                  onClosedTap: (item, variant) =>
                      _showClosedToast(item, closures, variant: variant),
                  tileWrapper: (item, tile) => OutOfTimeMark(
                    outOfTime: timing.isOutOfTime(item.id),
                    child: tile,
                  ),
                  buffetBanner: _buildBuffetBanner(cart, compact: true),
                ),
              ),
              VerticalDivider(width: 1, color: s.border),
              SizedBox(
                width: width < 1100 ? 340 : 400,
                child: CounterTicket(
                  gst: widget.gst,
                  title:
                      '${widget.table.displayTableName} · ${widget.coverLabel}',
                  isNewCover: widget.coverId == null,
                  waiterName: waiter?.fullName,
                  waiterColor: waiter != null
                      ? effectiveWaiterColor(waiter, widget.waiters)
                      : kNoWaiterColor,
                  canChangeWaiter: widget.canChangeWaiter && !_changingWaiter,
                  onChangeWaiter: _changeWaiter,
                  pax: _pax,
                  seatingCapacity: widget.table.effectiveSeatingCapacity,
                  otherSeatedGuests: widget.otherSeatedGuests,
                  hasPaxChange: _hasPaxChange,
                  onChangePax: widget.askPax
                      ? (v) => setState(() => _pax = v)
                      : null,
                  cart: cart,
                  outOfTimeItemIds: outOfTimeIds,
                  closedItemIds: closedItemIds,
                  sent: widget.sent,
                  sentTotal: widget.sentTotal,
                  editingSent: _editingSent,
                  editedSentQty: _editedSentQty,
                  diff: _sentDiff,
                  saving: _saving || _leaving,
                  onChangeQty: (ci, qty) =>
                      notifier.updateQty(ci.item.id, qty, ci.variant?.id),
                  onEditSent: widget.canEditSent
                      ? () => setState(() => _editingSent = true)
                      : null,
                  onChangeSentQty: (line, qty) => setState(() {
                    _editedSentQty[line.mergeKey] = qty.clamp(0, 999);
                  }),
                  onSend: () => _send(bill: false),
                  onBill: widget.canBill ? () => _send(bill: true) : null,
                  billPrintsOnly: widget.billPrintsOnly,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _changeWaiter() async {
    if (_changingWaiter || _saving) return;
    if (!await ensureAccess(context, 'tab.waiter') || !mounted) return;
    final res = await WaiterPickerDialog.show(
      context,
      tableName: widget.table.displayTableName,
      waiters: widget.waiters,
      currentWaiterId: _waiter?.id,
    );
    if (res == null || !res.picked || !mounted) return;
    final picked = res.waiter;
    setState(() => _changingWaiter = true);
    try {
      await safeApiCall(
        () => Backend.assignTableWaiter(
          companyId: widget.companyId,
          tableId: widget.table.sessionHostTableId,
          waiterId: picked?.id,
          waiterName: picked?.fullName,
          sessionId: widget.sessionId,
        ),
        timeout: const Duration(seconds: 15),
      );
      ref.invalidate(tablesProvider(widget.companyId));
      if (!mounted) return;
      setState(() => _waiter = picked);
      AppFeedback.success(
        context,
        picked == null
            ? 'Table ${widget.table.displayTableName} set to No waiter'
            : 'Table ${widget.table.displayTableName} assigned to ${picked.fullName}',
      );
    } catch (e) {
      if (mounted) AppFeedback.error(context, e);
    } finally {
      if (mounted) setState(() => _changingWaiter = false);
    }
  }

  Widget _cartPane(List<CartItem> cart, {VoidCallback? onClose}) {
    final notifier = ref.read(cartProvider(_tableId).notifier);
    final timing = watchMenuTiming(ref, widget.companyId);
    final closures = watchSessionClosures(ref, widget.companyId);
    final outOfTimeIds = {
      for (final ci in cart)
        if (timing.isOutOfTime(ci.item.id)) ci.item.id,
    };
    final closedItemIds = {
      for (final ci in cart)
        if (!ci.isBuffet &&
            closures.isItemClosed(ci.item.id, variantId: ci.variant?.id))
          '${ci.item.id}|${ci.variant?.id ?? ''}',
    };
    final waiter = _waiter;
    final waiterColor = waiter != null
        ? effectiveWaiterColor(waiter, widget.waiters)
        : kNoWaiterColor;
    final sentDiff = _sentDiff;
    return CartPane(
      gst: widget.gst,
      title:
          'Table ${widget.table.displayTableName} · ${widget.coverLabel}'
          '${widget.coverId == null ? ' (new)' : ''}',
      cart: cart,
      outOfTimeItemIds: outOfTimeIds,
      closedItemIds: closedItemIds,
      sent: widget.sent,
      sentTotal: widget.sentTotal,
      saving: _saving || _leaving,
      onChangeQty: (ci, qty) =>
          notifier.updateQty(ci.item.id, qty, ci.variant?.id),
      onClear: notifier.clear,
      onSend: () => _send(bill: false),
      onSendAndBill: widget.canBill ? () => _send(bill: true) : null,
      billPrintsOnly: widget.billPrintsOnly,
      onClose: onClose,
      showWaiterControls: widget.isMainSystem,
      waiterName: waiter?.fullName,
      waiterColor: waiterColor,
      canChangeWaiter: widget.canChangeWaiter && !_changingWaiter,
      onChangeWaiter: _changeWaiter,
      showPaxControl: widget.isMainSystem && widget.askPax,
      pax: _pax,
      seatingCapacity: widget.table.effectiveSeatingCapacity,
      otherSeatedGuests: widget.otherSeatedGuests,
      hasPaxChange: _hasPaxChange,
      onChangePax: (v) => setState(() => _pax = v),
      editingSent: _editingSent,
      canEditSent: widget.canEditSent,
      onToggleEditSent: widget.sent.isNotEmpty && widget.canEditSent
          ? () => setState(() => _editingSent = !_editingSent)
          : null,
      editedSentQty: _editedSentQty,
      onChangeSentQty: (line, qty) => setState(() {
        _editedSentQty[line.mergeKey] = qty.clamp(0, 999);
      }),
      sentDiff: sentDiff,
    );
  }

  Widget _categoryRow(
    TablesStyle s,
    String? category,
    int count, {
    Color? swatchColor,
  }) {
    final on = _category == category;
    final color = on ? TablesStyle.brand : s.ink;
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Material(
        color: on ? s.brandSoft : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          onTap: () => setState(() => _category = category),
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
            child: Row(
              children: [
                if (swatchColor != null) ...[
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: swatchColor,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: Text(
                    category ?? 'All',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: s.text(13, weight: FontWeight.w600, color: color),
                  ),
                ),
                Text('$count', style: s.text(12, color: s.mute)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// At the counter the cashier types straight away. Phones are left alone so
  /// the keyboard does not cover the menu.
  void _focusSearchOnce() {
    if (_searchReady) return;
    _searchReady = true;
    if (!widget.isMainSystem ||
        widget.startInEditSent ||
        !context.isWideWindow) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _searchFocus.requestFocus();
    });
  }

  /// Arrow keys in the search box choose which match Enter adds.
  KeyEventResult _onSearchKey(
    KeyEvent event,
    List<(Item, ItemVariant?)> visible,
  ) {
    if (!_highlight.handleKey(event, visible)) return KeyEventResult.ignored;
    setState(() {});
    return KeyEventResult.handled;
  }

  /// Enter in the search box adds the highlighted match (the first open one until
  /// the arrow keys move it) and selects the text, so the next item can be
  /// typed over it (Enter again adds one more).
  void _addHighlighted(
    List<(Item, ItemVariant?)> visible,
    SessionClosureIndex closures,
  ) {
    final keys = HardwareKeyboard.instance;
    // Ctrl/Cmd+Enter sends the KOT instead.
    if (keys.isControlPressed || keys.isMetaPressed) return;
    final index = _highlight.indexIn(visible);
    if (_saving || index < 0) return;
    final (item, variant) = visible[index];
    if (closures.isItemClosed(item.id, variantId: variant?.id)) {
      _showClosedToast(item, closures, variant: variant);
    } else {
      ref.read(cartProvider(_tableId).notifier).addItem(item, variant);
    }
    _search.selection = TextSelection(
      baseOffset: 0,
      extentOffset: _search.text.length,
    );
  }

  Widget _menu(
    TablesStyle s,
    List<(Item, ItemVariant?)> visible,
    List<CartItem> cart,
    MenuTimingView timing,
  ) {
    final closures = watchSessionClosures(ref, widget.companyId);
    _highlight.isClosed = (item, [variant]) =>
        closures.isItemClosed(item.id, variantId: variant?.id);
    final showImages =
        ref.watch(companyProvider(widget.companyId)).value?.showItemImages ??
        true;
    _focusSearchOnce();
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              IconButton(
                onPressed: _leave,
                tooltip: 'Back to table',
                icon: const Icon(Icons.arrow_back_rounded),
                style: IconButton.styleFrom(backgroundColor: s.soft),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Focus(
                  canRequestFocus: false,
                  skipTraversal: true,
                  onKeyEvent: (_, event) => _onSearchKey(event, visible),
                  child: TextField(
                    controller: _search,
                    focusNode: _searchFocus,
                    textCapitalization: TextCapitalization.sentences,
                    inputFormatters: const [FirstLetterCapsFormatter()],
                    onChanged: (_) => setState(_highlight.reset),
                    // Keeps the cursor in the box after Enter.
                    onEditingComplete: () {},
                    onSubmitted: (_) => _addHighlighted(visible, closures),
                    style: s.text(15),
                    decoration: InputDecoration(
                      hintText:
                          'Search menu  ( / )   Arrows = choose, Enter = add',
                      prefixIcon: const Icon(Icons.search_rounded, size: 20),
                      suffixIcon: _search.text.isEmpty
                          ? null
                          : IconButton(
                              icon: const Icon(Icons.clear_rounded, size: 18),
                              onPressed: () => setState(_search.clear),
                            ),
                      filled: true,
                      fillColor: s.panel,
                      isDense: true,
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide(color: s.line),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: const BorderSide(color: TablesStyle.brand),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton(
                onPressed: _toggleVoice,
                tooltip: _listening ? 'Stop listening' : 'Voice order',
                icon: Icon(
                  _listening ? Icons.stop_rounded : Icons.mic_none_rounded,
                  color: _listening ? s.occupied : null,
                ),
                style: IconButton.styleFrom(backgroundColor: s.soft),
              ),
            ],
          ),
        ),
        if (timing.isConfigured)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: MenuTimingChip(companyId: widget.companyId),
            ),
          ),
        if (_buildBuffetBanner(cart) case final banner?)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: banner,
          ),
        Expanded(
          child: visible.isEmpty
              ? Center(
                  child: Text(
                    'No items found',
                    style: s.text(14, color: s.mute),
                  ),
                )
              : () {
                  final cartQtyByKey = <String, int>{};
                  for (final ci in cart) {
                    final k = '${ci.item.id}_${ci.variant?.id ?? ''}';
                    cartQtyByKey[k] = (cartQtyByKey[k] ?? 0) + ci.qty;
                  }
                  final highlighted = _highlight.indexIn(visible);
                  final tileHeight = showImages ? 160.0 : 82.0;
                  return LayoutBuilder(
                    builder: (context, box) {
                      // Tiles at most 180 wide, as many as that needs.
                      final columns = ((box.maxWidth - 24) / (180 + 12))
                          .ceil()
                          .clamp(1, 100);
                      _highlight.setGrid(
                        columns: columns,
                        tileHeight: tileHeight,
                        spacing: 12,
                        topPadding: 0,
                      );
                      return GridView.builder(
                        controller: _highlight.scroll,
                        scrollCacheExtent: const ScrollCacheExtent.pixels(600),
                        padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: columns,
                          mainAxisExtent: tileHeight,
                          crossAxisSpacing: 12,
                          mainAxisSpacing: 12,
                        ),
                        itemCount: visible.length,
                        itemBuilder: (context, i) {
                          final (item, variant) = visible[i];
                          final key = '${item.id}_${variant?.id ?? ''}';
                          final closed = closures.isItemClosed(
                            item.id,
                            variantId: variant?.id,
                          );
                          final closedLabel = closed
                              ? closures.closedSessionNameFor(
                                  item.id,
                                  variantId: variant?.id,
                                )
                              : null;
                          return OutOfTimeMark(
                            key: ValueKey(key),
                            outOfTime: !closed && timing.isOutOfTime(item.id),
                            child: MenuTile(
                              item: item,
                              variant: variant,
                              showImage: showImages,
                              quantity: cartQtyByKey[key] ?? 0,
                              highlighted: i == highlighted,
                              isClosed: closed,
                              closedLabel: closedLabel,
                              onClosedTap: () => _showClosedToast(
                                item,
                                closures,
                                variant: variant,
                              ),
                              onTap: () {
                                if (_saving) return;
                                if (closed) {
                                  _showClosedToast(
                                    item,
                                    closures,
                                    variant: variant,
                                  );
                                  return;
                                }
                                ref
                                    .read(cartProvider(_tableId).notifier)
                                    .addItem(item, variant);
                              },
                            ),
                          );
                        },
                      );
                    },
                  );
                }(),
        ),
      ],
    );
  }
}
