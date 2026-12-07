import 'package:cafe/core/backend/backend.dart';
import 'package:cafe/core/services/local_parser_service.dart';
import 'package:cafe/core/utils/api_helper.dart';
import 'package:cafe/core/widgets/network_error_view.dart';
import 'package:cafe/features/orders/widgets/cart_pane.dart';
import 'package:cafe/features/orders/widgets/menu_tile.dart';
import 'package:cafe/features/orders/widgets/table_panel.dart';
import 'package:cafe/features/orders/widgets/tables_style.dart';
import 'package:cafe/models/models.dart';
import 'package:cafe/providers/providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:speech_to_text/speech_to_text.dart';

/// What the order page saved before it closed.
typedef OrderResult = ({
  String sessionId,
  String coverId,
  bool bill,
  List<(String, int)> sent,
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
  });

  final String companyId;
  final CafeTable table;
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

  @override
  ConsumerState<OrderComposerScreen> createState() =>
      _OrderComposerScreenState();
}

class _OrderComposerScreenState extends ConsumerState<OrderComposerScreen> {
  final _search = TextEditingController();
  final _searchFocus = FocusNode();
  final _speech = SpeechToText();
  final _parser = LocalParserService();

  String? _category;
  bool _saving = false;
  bool _cartOpen = false;
  bool _listening = false;
  String _heard = '';

  /// Cover row created for this order whose KOT has not been saved yet.
  String? _createdCoverId;

  String get _tableId => widget.table.id;

  @override
  void dispose() {
    _search.dispose();
    _searchFocus.dispose();
    _speech.cancel();
    super.dispose();
  }

  Future<void> _send({required bool bill}) async {
    if (_saving) return;
    final cart = ref.read(cartProvider(_tableId));
    if (cart.isEmpty) {
      // Nothing new: "go to bill" for what is already in the kitchen.
      final coverId = widget.coverId;
      final sessionId = widget.sessionId;
      if (bill && coverId != null && sessionId != null) {
        Navigator.of(context).pop<OrderResult>((
          sessionId: sessionId,
          coverId: coverId,
          bill: true,
          sent: const [],
        ));
      }
      return;
    }
    final user = ref.read(authStateProvider).value;
    if (user == null) return;

    final sent = [for (final ci in cart) (ci.itemName, ci.qty)];
    setState(() => _saving = true);
    try {
      var coverId = widget.coverId ?? _createdCoverId;
      final newSession = widget.newCoverSessionId;
      if (coverId == null && newSession != null) {
        final data = await Backend.createCover(
          sessionId: newSession,
          companyId: widget.companyId,
          coverNumber: widget.coverNumber,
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
        ),
        timeout: const Duration(seconds: 25),
      );
      _createdCoverId = null;
      ref.read(cartProvider(_tableId).notifier).clear();
      if (!mounted) return;
      Navigator.of(context).pop<OrderResult>((
        sessionId: result.sessionId,
        coverId: result.coverId,
        bill: bill,
        sent: sent,
      ));
    } catch (e, st) {
      debugPrint('SAVE_ORDER_ERROR: $e\n$st');
      if (!mounted) return;
      setState(() => _saving = false);
      AppFeedback.error(context, e, onRetry: () => _send(bill: bill));
    }
  }

  Future<void> _leave() async {
    if (_saving) return;
    if (_cartOpen) {
      setState(() => _cartOpen = false);
      return;
    }
    if (ref.read(cartProvider(_tableId)).isNotEmpty) {
      AppFeedback.warn(context, 'Send or clear the new items first');
      return;
    }
    final orphan = _createdCoverId;
    if (orphan != null) {
      try {
        await Backend.deleteCover(orphan);
      } catch (e) {
        // Harmless if it stays: covers without orders are never shown.
        debugPrint('Could not remove empty cover: $e');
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
                  onRetry: () =>
                      ref.invalidate(allItemsProvider(widget.companyId)),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _layout(TablesStyle s, List<Item> items, List<CartItem> cart) {
    final categories =
        items.map((i) => i.sectionLabel).whereType<String>().toSet().toList()
          ..sort();

    // Each variant is its own tile.
    final all = <(Item, ItemVariant?)>[
      for (final item in items)
        if (!item.hasVariants || item.variants.isEmpty)
          (item, null)
        else
          for (final v in item.variants) (item, v),
    ];
    final query = _search.text.trim().toLowerCase();
    final visible = all.where((e) {
      final (item, variant) = e;
      if (_category != null && item.sectionLabel != _category) return false;
      return query.isEmpty ||
          item.itemName.toLowerCase().contains(query) ||
          (variant?.variantName.toLowerCase().contains(query) ?? false);
    }).toList();

    final counts = <String?, int>{null: all.length};
    for (final (item, _) in all) {
      final label = item.sectionLabel;
      if (label != null) counts[label] = (counts[label] ?? 0) + 1;
    }

    return LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth >= 840;
        final menu = _menu(s, visible, cart);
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
                      _categoryRow(s, c, counts[c] ?? 0),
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

        final total =
            widget.sentTotal +
            cart.fold<double>(0, (a, ci) => a + ci.total) +
            CartPane.taxOf(cart);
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

  Widget _cartPane(List<CartItem> cart, {VoidCallback? onClose}) {
    final notifier = ref.read(cartProvider(_tableId).notifier);
    return CartPane(
      title:
          'Table ${widget.table.tableName} · ${widget.coverLabel}'
          '${widget.coverId == null ? ' (new)' : ''}',
      cart: cart,
      sent: widget.sent,
      sentTotal: widget.sentTotal,
      saving: _saving,
      onChangeQty: (ci, qty) =>
          notifier.updateQty(ci.item.id, qty, ci.variant?.id),
      onClear: notifier.clear,
      onSend: () => _send(bill: false),
      onSendAndBill: () => _send(bill: true),
      onClose: onClose,
    );
  }

  Widget _categoryRow(TablesStyle s, String? category, int count) {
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

  Widget _menu(
    TablesStyle s,
    List<(Item, ItemVariant?)> visible,
    List<CartItem> cart,
  ) {
    final showImages =
        ref.watch(companyProvider(widget.companyId)).value?.showItemImages ??
        true;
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
                child: TextField(
                  controller: _search,
                  focusNode: _searchFocus,
                  onChanged: (_) => setState(() {}),
                  style: s.text(15),
                  decoration: InputDecoration(
                    hintText: 'Search menu  (press /)',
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
        Expanded(
          child: visible.isEmpty
              ? Center(
                  child: Text(
                    'No items found',
                    style: s.text(14, color: s.mute),
                  ),
                )
              : GridView.builder(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                  gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 180,
                    mainAxisExtent: showImages ? 160 : 82,
                    crossAxisSpacing: 12,
                    mainAxisSpacing: 12,
                  ),
                  itemCount: visible.length,
                  itemBuilder: (context, i) {
                    final (item, variant) = visible[i];
                    final inCart = cart.where(
                      (ci) =>
                          ci.item.id == item.id &&
                          ci.variant?.id == variant?.id,
                    );
                    return MenuTile(
                      key: ValueKey('${item.id}_${variant?.id ?? ''}'),
                      item: item,
                      variant: variant,
                      showImage: showImages,
                      quantity: inCart.fold(0, (a, ci) => a + ci.qty),
                      onTap: () {
                        if (_saving) return;
                        ref
                            .read(cartProvider(_tableId).notifier)
                            .addItem(item, variant);
                      },
                    );
                  },
                ),
        ),
      ],
    );
  }
}
