import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../theme/app_colors.dart';
import '../../models/models.dart';

/// Reusable item grid tile for POS screens
class ItemGridTile extends StatelessWidget {
  final Item item;
  final VoidCallback onTap;
  final bool isInCart;
  final String? variantName;
  final String? foodType;

  const ItemGridTile({
    super.key,
    required this.item,
    required this.onTap,
    this.isInCart = false,
    this.variantName,
    this.foodType,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final displayFoodType = foodType ?? item.foodType;

    Color typeColor = Colors.green;
    if (displayFoodType == 'egg') typeColor = Colors.amber;
    if (displayFoodType == 'non-veg') typeColor = Colors.red;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        splashColor: AppColors.primaryAmber.withValues(alpha: 0.2),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          decoration: BoxDecoration(
            color: isInCart
                ? (isDark
                      ? AppColors.primaryAmber.withValues(alpha: 0.12)
                      : AppColors.primaryOrange.withValues(alpha: 0.08))
                : (isDark ? AppColors.darkCard : AppColors.lightCard),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: isInCart
                  ? (isDark ? AppColors.primaryAmber : AppColors.primaryOrange)
                  : (isDark
                        ? AppColors.darkBorder.withValues(alpha: 0.3)
                        : AppColors.lightBorder.withValues(alpha: 0.4)),
              width: isInCart ? 1.5 : 1,
            ),
          ),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final w = constraints.maxWidth;
              final h = constraints.maxHeight;
              final pad = (w * 0.1).clamp(6.0, 14.0);
              final nameSz = (w * 0.115).clamp(9.0, 13.0);
              final priceSz = (w * 0.135).clamp(10.0, 15.0);
              final labelSz = (w * 0.075).clamp(7.0, 9.0);
              final dotSz = (w * 0.075).clamp(6.0, 10.0);
              final iconSz = (w * 0.115).clamp(10.0, 14.0);
              final nameLines = h >= 100 ? 2 : 1;
              return Padding(
                padding: EdgeInsets.all(pad),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Container(
                          width: dotSz,
                          height: dotSz,
                          decoration: BoxDecoration(
                            color: typeColor,
                            shape: BoxShape.circle,
                          ),
                        ),
                        if (item.hasVariants && variantName == null)
                          Icon(
                            Icons.layers_rounded,
                            size: iconSz,
                            color: AppColors.primaryAmber,
                          ),
                      ],
                    ),
                    SizedBox(height: pad * 0.5),
                    Expanded(
                      child: Text(
                        variantName != null
                            ? '${item.itemName} ($variantName)'
                            : item.itemName,
                        style: GoogleFonts.inter(
                          fontSize: nameSz,
                          fontWeight: FontWeight.w600,
                          height: 1.2,
                        ),
                        maxLines: nameLines,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    SizedBox(height: pad * 0.3),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Flexible(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (item.hasVariants && variantName == null)
                                Text(
                                  'Starts from',
                                  style: GoogleFonts.inter(
                                    fontSize: labelSz,
                                    color: isDark
                                        ? AppColors.textWhiteMuted
                                        : AppColors.textDarkMuted,
                                  ),
                                ),
                              Text(
                                '₹${item.rate.toStringAsFixed(0)}',
                                style: GoogleFonts.inter(
                                  fontSize: priceSz,
                                  fontWeight: FontWeight.w700,
                                  color: isDark
                                      ? AppColors.primaryAmber
                                      : AppColors.primaryOrange,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                        if (isInCart)
                          Container(
                            padding: EdgeInsets.all((w * 0.03).clamp(2.0, 4.0)),
                            decoration: BoxDecoration(
                              color: isDark
                                  ? AppColors.primaryAmber
                                  : AppColors.primaryOrange,
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              Icons.check,
                              size: (w * 0.09).clamp(8.0, 12.0),
                              color: Colors.white,
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Cart item row in the billing panel
class CartItemRow extends StatelessWidget {
  final CartItem cartItem;
  final VoidCallback onIncrement;
  final VoidCallback onDecrement;
  final VoidCallback onRemove;

  const CartItemRow({
    super.key,
    required this.cartItem,
    required this.onIncrement,
    required this.onDecrement,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        final compact = w < 320;
        final imgSz = compact ? 32.0 : 38.0;
        final pad = compact ? 7.0 : 10.0;
        final nameSz = compact ? 11.0 : 13.0;
        final qtySz = compact ? 11.0 : 13.0;
        final qtyHPad = compact ? 6.0 : 8.0;
        final amtW = compact ? 46.0 : 54.0;
        final amtSz = compact ? 11.0 : 12.0;
        final gap = compact ? 8.0 : 10.0;

        return Dismissible(
          key: ValueKey(
            '${cartItem.item.id}_${cartItem.variant?.id ?? 'none'}',
          ),
          direction: DismissDirection.endToStart,
          onDismissed: (_) => onRemove(),
          background: Container(
            alignment: Alignment.centerRight,
            padding: const EdgeInsets.only(right: 12),
            decoration: BoxDecoration(
              color: AppColors.error.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(
              Icons.delete_outline,
              color: AppColors.error,
              size: 18,
            ),
          ),
          child: Container(
            padding: EdgeInsets.all(pad),
            margin: EdgeInsets.symmetric(
              vertical: compact ? 2 : 3,
              horizontal: 2,
            ),
            decoration: BoxDecoration(
              color: isDark
                  ? AppColors.darkCard.withValues(alpha: 0.8)
                  : AppColors.lightCard.withValues(alpha: 0.8),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: isDark
                    ? AppColors.darkBorder.withValues(alpha: 0.1)
                    : AppColors.lightBorder.withValues(alpha: 0.2),
              ),
            ),
            child: Row(
              children: [
                // Image
                Container(
                  width: imgSz,
                  height: imgSz,
                  margin: EdgeInsets.only(right: gap),
                  decoration: BoxDecoration(
                    color: isDark
                        ? Colors.white.withValues(alpha: 0.06)
                        : Colors.grey.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: isDark
                          ? Colors.white.withValues(alpha: 0.05)
                          : Colors.black.withValues(alpha: 0.05),
                    ),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: _buildCartItemImage(isDark, cartItem),
                  ),
                ),

                // Item name
                Expanded(
                  child: Text(
                    cartItem.itemName,
                    style: GoogleFonts.inter(
                      fontSize: nameSz,
                      fontWeight: FontWeight.w600,
                      color: isDark ? AppColors.textWhite : AppColors.textDark,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),

                SizedBox(width: gap),

                // Qty controls
                Container(
                  padding: const EdgeInsets.all(2),
                  decoration: BoxDecoration(
                    color: isDark
                        ? AppColors.darkBg.withValues(alpha: 0.6)
                        : AppColors.lightBg.withValues(alpha: 0.7),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: isDark
                          ? AppColors.darkBorder.withValues(alpha: 0.2)
                          : AppColors.lightBorder.withValues(alpha: 0.3),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _QtyButton(
                        icon: Icons.remove,
                        onTap: onDecrement,
                        isDark: isDark,
                        compact: compact,
                      ),
                      Padding(
                        padding: EdgeInsets.symmetric(horizontal: qtyHPad),
                        child: Text(
                          '${cartItem.qty}',
                          style: GoogleFonts.inter(
                            fontSize: qtySz,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      _QtyButton(
                        icon: Icons.add,
                        onTap: onIncrement,
                        isDark: isDark,
                        compact: compact,
                      ),
                    ],
                  ),
                ),

                SizedBox(width: gap),

                // Amount
                SizedBox(
                  width: amtW,
                  child: Text(
                    '₹${cartItem.total.toStringAsFixed(0)}',
                    textAlign: TextAlign.right,
                    style: GoogleFonts.inter(
                      fontSize: amtSz,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildCartItemImage(bool isDark, CartItem ci) {
    // Prefer variant image, fallback to item image
    final url = ci.variant?.imageUrl ?? ci.item.imageUrl;
    if (url != null && url.isNotEmpty) {
      return CachedNetworkImage(
        imageUrl: url,
        fit: BoxFit.cover,
        width: 36,
        height: 36,
        memCacheWidth: 110,
        maxWidthDiskCache: 200,
        fadeInDuration: const Duration(milliseconds: 200),
        fadeOutDuration: const Duration(milliseconds: 100),
        placeholder: (context, url) => Container(
          color: isDark
              ? Colors.white.withValues(alpha: 0.07)
              : Colors.black.withValues(alpha: 0.06),
        ),
        errorWidget: (_, __, ___) => const Center(
          child: Icon(Icons.fastfood_rounded, size: 18, color: Colors.grey),
        ),
      );
    }
    return const Center(
      child: Icon(Icons.fastfood_rounded, size: 18, color: Colors.grey),
    );
  }
}

class _QtyButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;
  final bool isDark;
  final bool compact;

  const _QtyButton({
    required this.icon,
    required this.onTap,
    required this.isDark,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final p = compact ? 4.0 : 5.0;
    final sz = compact ? 13.0 : 15.0;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: Padding(
          padding: EdgeInsets.all(p),
          child: Icon(icon, size: sz),
        ),
      ),
    );
  }
}

/// Group header chip for item categories
class GroupChip extends StatelessWidget {
  final String label;
  final bool isSelected;
  final VoidCallback onTap;

  const GroupChip({
    super.key,
    required this.label,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        decoration: BoxDecoration(
          color: isSelected
              ? (isDark ? AppColors.primaryAmber : AppColors.primaryOrange)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: isSelected
                ? Colors.transparent
                : (isDark
                      ? AppColors.darkBorder.withValues(alpha: 0.4)
                      : AppColors.lightBorder),
          ),
        ),
        child: Text(
          label,
          style: GoogleFonts.inter(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: isSelected
                ? Colors.white
                : (isDark ? AppColors.textWhiteMuted : AppColors.textDarkMuted),
          ),
        ),
      ),
    );
  }
}

/// New Category Card for Group Mode
class CategoryCard extends StatelessWidget {
  final String label;
  final String? imageUrl;
  final int itemCount;
  final double minPrice;
  final bool isSelected;
  final VoidCallback onTap;

  const CategoryCard({
    super.key,
    required this.label,
    this.imageUrl,
    required this.itemCount,
    required this.minPrice,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        width: 150,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: isDark ? AppColors.darkCard : AppColors.lightCard,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isSelected
                ? (isDark ? AppColors.primaryAmber : AppColors.primaryOrange)
                : (isDark
                      ? AppColors.darkBorder.withValues(alpha: 0.2)
                      : AppColors.lightBorder.withValues(alpha: 0.3)),
            width: isSelected ? 2 : 1,
          ),
          boxShadow: [
            if (isSelected)
              BoxShadow(
                color:
                    (isDark ? AppColors.primaryAmber : AppColors.primaryOrange)
                        .withValues(alpha: 0.2),
                blurRadius: 8,
                offset: const Offset(0, 4),
              ),
          ],
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: isDark
                    ? Colors.white.withValues(alpha: 0.05)
                    : Colors.grey.withValues(alpha: 0.05),
                borderRadius: BorderRadius.circular(12),
              ),
              child: imageUrl != null && imageUrl!.isNotEmpty
                  ? CachedNetworkImage(
                      imageUrl: imageUrl!,
                      height: 40,
                      width: 40,
                      memCacheWidth: 120,
                      maxWidthDiskCache: 200,
                      fadeInDuration: const Duration(milliseconds: 200),
                      fadeOutDuration: const Duration(milliseconds: 100),
                      placeholder: (context, url) => Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: isDark
                              ? Colors.white.withValues(alpha: 0.07)
                              : Colors.black.withValues(alpha: 0.06),
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      errorWidget: (_, __, ___) =>
                          const Icon(Icons.fastfood_rounded, size: 30),
                    )
                  : const Icon(
                      Icons.fastfood_rounded,
                      size: 30,
                      color: AppColors.primaryAmber,
                    ),
            ),
            const SizedBox(height: 12),
            Text(
              label,
              style: GoogleFonts.inter(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: isDark ? AppColors.textWhite : AppColors.textDark,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 4),
            Text(
              '$itemCount items',
              style: GoogleFonts.inter(
                fontSize: 11,
                color: isDark
                    ? AppColors.textWhiteMuted
                    : AppColors.textDarkMuted,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'from ₹${minPrice.toStringAsFixed(0)}',
              style: GoogleFonts.inter(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: Colors.teal[400],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// New Item Variant Row for horizontal list items
class ItemVariantRow extends StatelessWidget {
  final String name;
  final String? subtitle;
  final double price;
  final String foodType;
  final String? imageUrl;
  final int cartCount;
  final bool isAvailable;
  final VoidCallback onTap;

  const ItemVariantRow({
    super.key,
    required this.name,
    this.subtitle,
    required this.price,
    required this.foodType,
    this.imageUrl,
    this.cartCount = 0,
    this.isAvailable = true,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    Color typeColor = Colors.green;
    if (foodType == 'egg') typeColor = Colors.amber;
    if (foodType == 'non-veg') typeColor = Colors.red;

    return Opacity(
      opacity: isAvailable ? 1.0 : 0.6,
      child: InkWell(
        onTap: isAvailable ? onTap : null,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: isDark
                    ? AppColors.darkBorder.withValues(alpha: 0.1)
                    : AppColors.lightBorder.withValues(alpha: 0.1),
              ),
            ),
          ),
          child: Row(
            children: [
              // Image
              Container(
                width: 50,
                height: 50,
                decoration: BoxDecoration(
                  color: isDark
                      ? Colors.white.withValues(alpha: 0.05)
                      : Colors.grey.withValues(alpha: 0.05),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: imageUrl != null && imageUrl!.isNotEmpty
                    ? ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: CachedNetworkImage(
                          imageUrl: imageUrl!,
                          fit: BoxFit.cover,
                          fadeInDuration: const Duration(milliseconds: 200),
                          fadeOutDuration: const Duration(milliseconds: 100),
                          placeholder: (context, url) => Container(
                            color: isDark
                                ? Colors.white.withValues(alpha: 0.07)
                                : Colors.black.withValues(alpha: 0.06),
                          ),
                          errorWidget: (_, __, ___) =>
                              const Icon(Icons.fastfood_rounded),
                        ),
                      )
                    : const Icon(
                        Icons.fastfood_rounded,
                        color: Colors.grey,
                        size: 24,
                      ),
              ),
              const SizedBox(width: 12),

              // Info
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: typeColor,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          name,
                          style: GoogleFonts.inter(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (cartCount > 0) ...[
                          const SizedBox(width: 12),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.teal.withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              '$cartCount added',
                              style: GoogleFonts.inter(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                color: Colors.teal[400],
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        subtitle!,
                        style: GoogleFonts.inter(
                          fontSize: 11,
                          color: isDark
                              ? AppColors.textWhiteMuted
                              : AppColors.textDarkMuted,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                    if (!isAvailable) ...[
                      const SizedBox(height: 4),
                      Text(
                        'Out of Stock',
                        style: GoogleFonts.inter(
                          fontSize: 10,
                          color: AppColors.error,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ],
                ),
              ),

              // Price
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    '₹${price.toStringAsFixed(0)}',
                    style: GoogleFonts.inter(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    'incl. GST',
                    style: GoogleFonts.inter(
                      fontSize: 10,
                      color: isDark
                          ? AppColors.textWhiteMuted
                          : AppColors.textDarkMuted,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Compact Tile for Category Variants
/// Compact photo card for the POS menu grid: full-bleed photo on top, the
/// veg / egg / non-veg mark, a 2-line name, the price, and a quick add button
/// that turns into a − n + stepper once the item is in the cart.
class SimpleVariantTile extends StatelessWidget {
  final String name;
  final double price;
  final String foodType;
  final String? imageUrl;
  final int cartCount;
  final bool isAvailable;
  final VoidCallback onTap;
  final VoidCallback? onRemove;

  /// Fixed height of the text/controls area below the photo. The grid uses
  /// it to size tiles so the photo keeps roughly a 5:4 shape.
  static const double infoHeight = 86;

  const SimpleVariantTile({
    super.key,
    required this.name,
    required this.price,
    required this.foodType,
    this.imageUrl,
    this.cartCount = 0,
    this.isAvailable = true,
    required this.onTap,
    this.onRemove,
  });

  Color get _typeColor => switch (foodType) {
    'egg' => const Color(0xFFB7791F),
    'non-veg' => const Color(0xFFC62828),
    _ => const Color(0xFF1B873F),
  };

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = isDark ? AppColors.primaryAmber : AppColors.primaryOrange;
    final inCart = cartCount > 0;
    const radius = 14.0;

    return Opacity(
      opacity: isAvailable ? 1 : 0.5,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        decoration: BoxDecoration(
          color: isDark ? AppColors.darkCard : AppColors.lightSurface,
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(
            color: inCart
                ? accent
                : (isDark
                      ? AppColors.darkBorder.withValues(alpha: 0.5)
                      : AppColors.lightBorder.withValues(alpha: 0.6)),
            width: inCart ? 1.5 : 1,
          ),
          boxShadow: [
            BoxShadow(
              color: inCart
                  ? accent.withValues(alpha: 0.12)
                  : Colors.black.withValues(alpha: isDark ? 0.2 : 0.04),
              blurRadius: inCart ? 12 : 6,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(radius - 1),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: isAvailable ? onTap : null,
              splashColor: accent.withValues(alpha: 0.12),
              highlightColor: accent.withValues(alpha: 0.05),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: _buildPhoto(isDark, accent)),
                  SizedBox(
                    height: infoHeight,
                    child: _buildInfo(isDark, accent),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPhoto(bool isDark, Color accent) {
    final placeholderColor = isDark
        ? Colors.white.withValues(alpha: 0.06)
        : const Color(0xFFFFF3E0);
    final fallback = Container(
      color: placeholderColor,
      alignment: Alignment.center,
      child: Icon(
        Icons.fastfood_rounded,
        color: accent.withValues(alpha: 0.45),
        size: 28,
      ),
    );
    return Stack(
      fit: StackFit.expand,
      children: [
        if (imageUrl != null && imageUrl!.isNotEmpty)
          CachedNetworkImage(
            imageUrl: imageUrl!,
            fit: BoxFit.cover,
            // Decode at ~2x the tile width so photos stay sharp on high-DPI
            // screens while still being cheap to scroll.
            memCacheWidth: 400,
            maxWidthDiskCache: 600,
            fadeInDuration: const Duration(milliseconds: 200),
            fadeOutDuration: const Duration(milliseconds: 100),
            placeholder: (_, __) => Container(color: placeholderColor),
            errorWidget: (_, __, ___) => fallback,
          )
        else
          fallback,
        Positioned(top: 6, left: 6, child: _buildFoodMark()),
        if (cartCount > 0)
          Positioned(
            top: 6,
            right: 6,
            child: Container(
              constraints: const BoxConstraints(minWidth: 22),
              height: 22,
              padding: const EdgeInsets.symmetric(horizontal: 6),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: accent,
                borderRadius: BorderRadius.circular(11),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.25),
                    blurRadius: 4,
                    offset: const Offset(0, 1),
                  ),
                ],
              ),
              child: Text(
                '$cartCount',
                style: GoogleFonts.inter(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                ),
              ),
            ),
          ),
      ],
    );
  }

  /// Indian veg / egg / non-veg symbol: coloured square outline with a dot,
  /// on a small white chip so it reads on any photo.
  Widget _buildFoodMark() {
    return Container(
      width: 18,
      height: 18,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(4),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.25),
            blurRadius: 3,
            offset: const Offset(0, 1),
          ),
        ],
      ),
      child: Container(
        width: 10,
        height: 10,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          border: Border.all(color: _typeColor, width: 1.5),
          borderRadius: BorderRadius.circular(2),
        ),
        child: Container(
          width: 4,
          height: 4,
          decoration: BoxDecoration(color: _typeColor, shape: BoxShape.circle),
        ),
      ),
    );
  }

  Widget _buildInfo(bool isDark, Color accent) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 8, 8, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: 34,
            child: Text(
              name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.inter(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                height: 1.3,
                color: isDark ? Colors.white : AppColors.textDark,
              ),
            ),
          ),
          const Spacer(),
          Row(
            children: [
              Expanded(
                child: Text(
                  '₹${price.toStringAsFixed(0)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: isDark
                        ? AppColors.primaryAmber
                        : const Color(0xFFB23C00),
                  ),
                ),
              ),
              if (cartCount > 0 && onRemove != null)
                _buildStepper(accent)
              else
                _buildAddButton(accent),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildAddButton(Color accent) {
    return Material(
      color: accent.withValues(alpha: 0.1),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: BorderSide(color: accent.withValues(alpha: 0.4)),
      ),
      child: InkWell(
        onTap: isAvailable ? onTap : null,
        borderRadius: BorderRadius.circular(8),
        child: SizedBox(
          width: 28,
          height: 28,
          child: Icon(Icons.add_rounded, size: 18, color: accent),
        ),
      ),
    );
  }

  Widget _buildStepper(Color accent) {
    Widget stepButton(IconData icon, VoidCallback? onPressed) => InkWell(
      onTap: onPressed,
      borderRadius: BorderRadius.circular(8),
      child: SizedBox(
        width: 26,
        height: 28,
        child: Icon(icon, size: 16, color: Colors.white),
      ),
    );
    return Container(
      height: 28,
      decoration: BoxDecoration(
        color: accent,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Material(
        color: Colors.transparent,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            stepButton(Icons.remove_rounded, onRemove),
            ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 14),
              child: Text(
                '$cartCount',
                textAlign: TextAlign.center,
                style: GoogleFonts.inter(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                ),
              ),
            ),
            stepButton(Icons.add_rounded, isAvailable ? onTap : null),
          ],
        ),
      ),
    );
  }
}

/// Image-free menu tile — a compact, list-style card (Petpooja-style) showing a
/// veg/non-veg marker, item name, price and a quick add control. Used when the
/// company disables item images so the POS menu stays dense and fast.
class CompactVariantTile extends StatelessWidget {
  final String name;
  final double price;
  final String foodType;
  final int cartCount;
  final bool isAvailable;
  final VoidCallback onTap;

  const CompactVariantTile({
    super.key,
    required this.name,
    required this.price,
    required this.foodType,
    this.cartCount = 0,
    this.isAvailable = true,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = isDark ? AppColors.primaryAmber : AppColors.primaryOrange;
    final inCart = cartCount > 0;

    Color typeColor = Colors.green;
    if (foodType == 'egg') typeColor = Colors.amber.shade700;
    if (foodType == 'non-veg') typeColor = Colors.red;

    return Opacity(
      opacity: isAvailable ? 1 : 0.5,
      child: InkWell(
        onTap: isAvailable ? onTap : null,
        borderRadius: BorderRadius.circular(12),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.fromLTRB(10, 6, 8, 6),
          decoration: BoxDecoration(
            color: inCart
                ? accent.withValues(alpha: isDark ? 0.12 : 0.07)
                : (isDark ? AppColors.darkCard : AppColors.lightCard),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: inCart
                  ? accent
                  : (isDark
                        ? AppColors.darkBorder.withValues(alpha: 0.2)
                        : AppColors.lightBorder.withValues(alpha: 0.4)),
              width: inCart ? 1.5 : 1,
            ),
          ),
          child: Row(
            children: [
              // Veg / non-veg marker (square, like FSSAI menu marks)
              Container(
                width: 14,
                height: 14,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(3),
                  border: Border.all(color: typeColor, width: 1.5),
                ),
                child: Center(
                  child: Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      color: typeColor,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              // Name + price
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Flexible(
                      child: Text(
                        name,
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          height: 1.15,
                          color: isDark
                              ? AppColors.textWhite
                              : AppColors.textDark,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '₹${price.toStringAsFixed(0)}',
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: accent,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              // Quick add / count control
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: inCart ? accent : accent.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(9),
                ),
                alignment: Alignment.center,
                child: inCart
                    ? Text(
                        '$cartCount',
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      )
                    : Icon(Icons.add_rounded, size: 18, color: accent),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Horizontal navigation chip for categories
class ItemCategoryChip extends StatelessWidget {
  final String label;
  final bool isSelected;
  final VoidCallback onTap;

  const ItemCategoryChip({
    super.key,
    required this.label,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: isSelected
                ? (isDark ? AppColors.primaryAmber : AppColors.primaryOrange)
                : (isDark
                      ? Colors.white.withValues(alpha: 0.05)
                      : Colors.black.withValues(alpha: 0.04)),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: isSelected
                  ? (isDark ? AppColors.primaryAmber : AppColors.primaryOrange)
                  : (isDark
                        ? Colors.white.withValues(alpha: 0.1)
                        : Colors.black.withValues(alpha: 0.08)),
              width: 1,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (isSelected) ...[
                Icon(Icons.check_circle_rounded, size: 14, color: Colors.white),
                const SizedBox(width: 4),
              ],
              Text(
                label,
                style: GoogleFonts.inter(
                  fontSize: 12,
                  fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                  color: isSelected
                      ? Colors.white
                      : (isDark
                            ? AppColors.textWhiteMuted
                            : AppColors.textDarkMuted),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
