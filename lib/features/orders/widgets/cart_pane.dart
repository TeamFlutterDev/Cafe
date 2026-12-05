import 'package:cafe/features/orders/widgets/table_panel.dart';
import 'package:cafe/features/orders/widgets/tables_style.dart';
import 'package:cafe/models/models.dart';
import 'package:flutter/material.dart';

/// The always-visible cart: unsent items, what the kitchen has, and totals.
class CartPane extends StatelessWidget {
  const CartPane({
    super.key,
    required this.title,
    required this.cart,
    required this.sent,
    required this.sentTotal,
    required this.saving,
    required this.onChangeQty,
    required this.onClear,
    required this.onSend,
    required this.onSendAndBill,
    this.onClose,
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
  final VoidCallback onSendAndBill;

  /// Set when shown as a bottom sheet on narrow screens.
  final VoidCallback? onClose;

  /// Same tax rule the backend applies when saving the order.
  static double taxOf(Iterable<CartItem> cart) => cart.fold(0, (a, ci) {
    if (!ci.item.isTaxable) return a;
    final rate = ci.variant?.gstRate ?? ci.item.gstRate;
    return a + ci.total * rate / 100;
  });

  @override
  Widget build(BuildContext context) {
    final s = TablesStyle(context);
    final count = cart.fold<int>(0, (a, ci) => a + ci.qty);
    final subtotal = cart.fold<double>(0, (a, ci) => a + ci.total);
    final tax = taxOf(cart);

    return Material(
      color: s.panel,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 14, 12, 14),
            child: Row(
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
                      Text('Cart', style: s.text(18, weight: FontWeight.w800)),
                      Text(title, style: s.text(13, color: s.mute)),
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
                    child: _label(s, 'Already sent to kitchen'),
                  ),
                  for (final l in sent)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              l.name,
                              style: s.text(13, color: s.mute),
                            ),
                          ),
                          Text('× ${l.qty}', style: s.text(13, color: s.mute)),
                          SizedBox(
                            width: 70,
                            child: Text(
                              rupees(l.amount),
                              textAlign: TextAlign.right,
                              style: s.text(13, color: s.mute),
                            ),
                          ),
                        ],
                      ),
                    ),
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
                  if (sentTotal > 0) _total(s, 'Already sent', sentTotal),
                  _total(s, 'New items', subtotal),
                  if (tax > 0) _total(s, 'GST on new items', tax),
                  _total(s, 'Total', sentTotal + subtotal + tax, big: true),
                  const SizedBox(height: 10),
                  TablesButton(
                    label: count == 0
                        ? 'Send KOT'
                        : 'Send KOT · $count item${count == 1 ? '' : 's'}',
                    onPressed: cart.isEmpty ? null : onSend,
                    busy: saving,
                    background: TablesStyle.brand,
                    foreground: Colors.white,
                    height: 52,
                  ),
                  const SizedBox(height: 8),
                  TablesButton(
                    label: 'Save & go to bill',
                    onPressed: saving || (cart.isEmpty && sent.isEmpty)
                        ? null
                        : onSendAndBill,
                    background: s.soft,
                    foreground: s.ink,
                  ),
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
          Text(rupees(value), style: style),
        ],
      ),
    );
  }

  Widget _cartLine(TablesStyle s, CartItem ci) {
    Widget step(IconData icon, String tip, int qty) => IconButton(
      onPressed: saving ? null : () => onChangeQty(ci, qty),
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
                Text(ci.itemName, style: s.text(14, weight: FontWeight.w600)),
                Text(
                  '${rupees(ci.rate)} each',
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
                step(Icons.remove_rounded, 'Less', ci.qty - 1),
                Text('${ci.qty}', style: s.text(14, weight: FontWeight.w800)),
                step(Icons.add_rounded, 'More', ci.qty + 1),
              ],
            ),
          ),
          SizedBox(
            width: 62,
            child: Text(
              rupees(ci.total),
              textAlign: TextAlign.right,
              style: s.text(14, weight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}
