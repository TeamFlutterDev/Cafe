import 'package:cafe/core/widgets/app_image.dart';
import 'package:cafe/core/widgets/window_class.dart';
import 'package:cafe/features/orders/widgets/counter_style.dart';
import 'package:cafe/features/orders/widgets/tables_style.dart';
import 'package:cafe/models/models.dart';
import 'package:flutter/material.dart';
import 'package:cafe/core/widgets/money_text.dart';

/// A dish (or variant) on the order page; shows a badge once in the cart.
class MenuTile extends StatelessWidget {
  const MenuTile({
    super.key,
    required this.item,
    required this.variant,
    required this.showImage,
    required this.quantity,
    required this.onTap,
    this.highlighted = false,
    this.isClosed = false,
    this.closedLabel,
    this.onClosedTap,
  });

  final Item item;
  final ItemVariant? variant;
  final bool showImage;
  final int quantity;
  final VoidCallback onTap;
  final bool isClosed;
  final String? closedLabel;
  final VoidCallback? onClosedTap;

  /// Enter in the search box adds this one.
  final bool highlighted;

  static String nameOf(Item item, ItemVariant? variant) =>
      variant == null || variant.variantName.toLowerCase() == 'default'
      ? item.itemName
      : variant.variantName;

  @override
  Widget build(BuildContext context) {
    final s = TablesStyle(context);
    final name = nameOf(item, variant);
    final url = variant?.imageUrl ?? item.imageUrl;
    final type = variant?.foodType ?? item.foodType;
    final typeColor = switch (type) {
      'egg' => Colors.amber.shade700,
      'non-veg' => s.occupied,
      _ => s.free,
    };
    final fallback = ColoredBox(
      color: s.brandSoft,
      child: Center(
        child: Text(
          name.isEmpty ? '?' : name.substring(0, 1).toUpperCase(),
          style: s.text(26, weight: FontWeight.w800, color: TablesStyle.brand),
        ),
      ),
    );

    final imageWidget = AppImage(
      url: url,
      memCacheWidth: 360,
      maxWidthDiskCache: 500,
      fallback: fallback,
    );

    return Opacity(
      opacity: isClosed ? 0.78 : 1.0,
      child: Material(
        color: isClosed
            ? s.soft
            : (highlighted ? s.brandSoft : s.panel),
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(
            color: highlighted
                ? TablesStyle.brand
                : isClosed
                ? s.occupied.withValues(alpha: 0.55)
                : (quantity > 0 ? TablesStyle.brand : s.line),
            width: highlighted
                ? 3
                : isClosed
                ? 1.4
                : (quantity > 0 ? 2 : 1),
          ),
        ),
        child: InkWell(
          onTap: isClosed ? onClosedTap : onTap,
          child: Stack(
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (showImage)
                    Expanded(
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          if (isClosed)
                            ColorFiltered(
                              colorFilter: const ColorFilter.matrix([
                                0.2126, 0.7152, 0.0722, 0, 0,
                                0.2126, 0.7152, 0.0722, 0, 0,
                                0.2126, 0.7152, 0.0722, 0, 0,
                                0, 0, 0, 1, 0,
                              ]),
                              child: imageWidget,
                            )
                          else
                            imageWidget,
                          if (isClosed)
                            Container(
                              color: Colors.black.withValues(alpha: 0.35),
                            ),
                          if (isClosed)
                            Center(
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: s.occupied.withValues(alpha: 0.94),
                                  borderRadius: BorderRadius.circular(7),
                                  border: Border.all(
                                    color: Colors.white.withValues(alpha: 0.65),
                                  ),
                                ),
                                child: Text(
                                  closedLabel == null || closedLabel!.isEmpty
                                      ? 'ITEM CLOSED'
                                      : 'CLOSED · ${closedLabel!.toUpperCase()}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: s.text(
                                    10,
                                    weight: FontWeight.w800,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          name,
                          maxLines: showImage ? 1 : 2,
                          overflow: TextOverflow.ellipsis,
                          style: s.text(
                            13,
                            weight: FontWeight.w700,
                            color: isClosed ? s.mute : null,
                          ).copyWith(
                            decoration:
                                isClosed ? TextDecoration.lineThrough : null,
                          ),
                        ),
                        Row(
                          children: [
                            Expanded(
                              // One line, also beside the key label.
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: MoneyText(
                                  rupees(item.effectiveRateFor(variant)),
                                  style: s.text(
                                    13,
                                    weight: FontWeight.w700,
                                    color: isClosed
                                        ? s.mute
                                        : TablesStyle.brand,
                                  ),
                                ),
                              ),
                            ),
                            if (highlighted &&
                                !isClosed &&
                                context.isWideWindow) ...[
                              const KeyCap('Enter'),
                              const SizedBox(width: 4),
                            ],
                            if (isClosed) ...[
                              if (!showImage)
                                Container(
                                  margin: const EdgeInsets.only(right: 4),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 5,
                                    vertical: 1,
                                  ),
                                  decoration: BoxDecoration(
                                    color: s.occupied.withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(5),
                                  ),
                                  child: Text(
                                    closedLabel == null
                                        ? 'CLOSED'
                                        : 'CLOSED · $closedLabel',
                                    style: s.text(
                                      9.5,
                                      weight: FontWeight.w800,
                                      color: s.occupied,
                                    ),
                                  ),
                                ),
                              Icon(
                                Icons.lock_outline_rounded,
                                size: 15,
                                color: s.occupied,
                              ),
                            ] else
                              Icon(
                                Icons.stop_circle_outlined,
                                size: 15,
                                color: typeColor,
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (quantity > 0 && !isClosed)
                Positioned(
                  top: 6,
                  right: 6,
                  child: CircleAvatar(
                    radius: 13,
                    backgroundColor: TablesStyle.brand,
                    child: Text(
                      '$quantity',
                      style: s.text(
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
