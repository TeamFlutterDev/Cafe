import 'package:cached_network_image/cached_network_image.dart';
import 'package:cafe/features/orders/widgets/tables_style.dart';
import 'package:cafe/models/models.dart';
import 'package:flutter/material.dart';

/// A dish (or variant) on the order page; shows a badge once in the cart.
class MenuTile extends StatelessWidget {
  const MenuTile({
    super.key,
    required this.item,
    required this.variant,
    required this.showImage,
    required this.quantity,
    required this.onTap,
  });

  final Item item;
  final ItemVariant? variant;
  final bool showImage;
  final int quantity;
  final VoidCallback onTap;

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

    return Material(
      color: s.panel,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: quantity > 0 ? TablesStyle.brand : s.line,
          width: quantity > 0 ? 2 : 1,
        ),
      ),
      child: InkWell(
        onTap: onTap,
        child: Stack(
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (showImage)
                  Expanded(
                    child: url == null || url.isEmpty
                        ? fallback
                        : CachedNetworkImage(
                            imageUrl: url,
                            fit: BoxFit.cover,
                            errorWidget: (_, _, _) => fallback,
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
                        style: s.text(13, weight: FontWeight.w700),
                      ),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              rupees(item.effectiveRateFor(variant)),
                              style: s.text(
                                13,
                                weight: FontWeight.w700,
                                color: TablesStyle.brand,
                              ),
                            ),
                          ),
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
            if (quantity > 0)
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
    );
  }
}
