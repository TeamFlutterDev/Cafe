import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../theme/app_colors.dart';
import '../../features/pos/widgets/menu_timing_chip.dart';
import '../../models/models.dart';
import 'app_image.dart';
import 'package:cafe/core/widgets/money_text.dart';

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
              final nameSz = (w * 0.115).clamp(11.0, 15.0);
              final priceSz = (w * 0.135).clamp(12.0, 16.0);
              final labelSz = (w * 0.085).clamp(9.5, 11.5);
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
                              MoneyText(
                                '₹${item.rate.toStringAsFixed(0)}',
                                fit: true,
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
  final VoidCallback? onEditNote;
  final VoidCallback? onClearNote;
  final bool isOutOfTime;
  final bool isSessionClosed;

  /// Bumps the row text for the main POS order drawer.
  final bool largeText;

  const CartItemRow({
    super.key,
    required this.cartItem,
    required this.onIncrement,
    required this.onDecrement,
    required this.onRemove,
    this.onEditNote,
    this.onClearNote,
    this.isOutOfTime = false,
    this.isSessionClosed = false,
    this.largeText = false,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = isDark ? AppColors.primaryAmber : AppColors.primaryOrange;
    final hasNote = cartItem.notes != null && cartItem.notes!.trim().isNotEmpty;

    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        final compact = w < 310;
        final imgSz = compact ? 32.0 : 36.0;
        final pad = compact ? 7.0 : 9.0;
        final bump = largeText ? 1.5 : 0.0;
        final nameSz = (compact ? 11.5 : 12.5) + bump;
        final qtySz = (compact ? 11.0 : 12.0) + bump;
        final qtyHPad = compact ? 5.0 : 7.0;
        final amtW = (compact ? 44.0 : 50.0) + bump * 6;
        final amtSz = (compact ? 11.5 : 12.5) + bump;
        final gap = compact ? 6.0 : 8.0;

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
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(
              Icons.delete_outline,
              color: AppColors.error,
              size: 18,
            ),
          ),
          child: Container(
            padding: EdgeInsets.all(pad),
            margin: const EdgeInsets.symmetric(vertical: 3, horizontal: 2),
            decoration: BoxDecoration(
              color: isDark
                  ? AppColors.darkCard
                  : AppColors.lightSurface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: isDark
                    ? AppColors.darkBorder.withValues(alpha: 0.45)
                    : AppColors.lightBorder.withValues(alpha: 0.65),
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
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
                              : Colors.black.withValues(alpha: 0.06),
                        ),
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: _buildCartItemImage(isDark, cartItem),
                      ),
                    ),

                    // Item name + clean single-line rate & note link
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Wrap(
                            spacing: 4,
                            runSpacing: 2,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                cartItem.itemName,
                                style: GoogleFonts.inter(
                                  fontSize: nameSz,
                                  fontWeight: FontWeight.w700,
                                  color: isDark
                                      ? AppColors.textWhite
                                      : AppColors.textDark,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              if (cartItem.isBuffet) ...[
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 5,
                                    vertical: 1.5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: accent.withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(5),
                                  ),
                                  child: Text(
                                    'BUFFET',
                                    style: GoogleFonts.inter(
                                      fontSize: 9,
                                      fontWeight: FontWeight.w800,
                                      color: accent,
                                    ),
                                  ),
                                ),
                                if (cartItem.buffetSelection != null &&
                                    cartItem.buffetSelection!.breakdown.groupFreeAdults >
                                        0)
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 5,
                                      vertical: 1.5,
                                    ),
                                    decoration: BoxDecoration(
                                      color: AppColors.success.withValues(
                                        alpha: 0.16,
                                      ),
                                      borderRadius: BorderRadius.circular(5),
                                    ),
                                    child: Text(
                                      cartItem
                                          .buffetSelection!
                                          .session
                                          .groupOfferLabel
                                          .toUpperCase(),
                                      style: GoogleFonts.inter(
                                        fontSize: 9,
                                        fontWeight: FontWeight.w800,
                                        color: AppColors.success,
                                      ),
                                    ),
                                  ),
                              ],
                              if (isOutOfTime) const OutOfTimeBadge(compact: true),
                              if (isSessionClosed)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 5,
                                    vertical: 1.5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppColors.error.withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(5),
                                  ),
                                  child: Text(
                                    'CLOSED',
                                    style: GoogleFonts.inter(
                                      fontSize: 9,
                                      fontWeight: FontWeight.w800,
                                      color: AppColors.error,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 2),
                          Row(
                            children: [
                              Flexible(
                                child: MoneyText(
                                  cartItem.isBuffet
                                      ? (cartItem.buffetSelection != null &&
                                              !cartItem
                                                  .buffetSelection!
                                                  .breakdown
                                                  .isSimpleAdultOnly
                                            ? '${cartItem.buffetSelection!.breakdown.totalCovers} Covers'
                                                  '${cartItem.buffetSelection!.breakdown.totalSavings > 0 ? ' · Saved ₹${cartItem.buffetSelection!.breakdown.totalSavings.toStringAsFixed(0)}' : ''}'
                                            : '₹${cartItem.rate.toStringAsFixed(0)}/guest')
                                      : '₹${cartItem.rate.toStringAsFixed(0)}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.inter(
                                    fontSize: 11 + bump,
                                    fontWeight: FontWeight.w500,
                                    color: isDark
                                        ? AppColors.textWhiteMuted
                                        : AppColors.textDarkMuted,
                                  ),
                                ),
                              ),
                              if (onEditNote != null) ...[
                                Text(
                                  ' · ',
                                  style: GoogleFonts.inter(
                                    fontSize: 11 + bump,
                                    color: isDark
                                        ? AppColors.textWhiteMuted
                                        : AppColors.textDarkMuted,
                                  ),
                                ),
                                InkWell(
                                  onTap: onEditNote,
                                  borderRadius: BorderRadius.circular(4),
                                  child: Text(
                                    hasNote ? 'Edit note' : '+ Note',
                                    style: GoogleFonts.inter(
                                      fontSize: 10.5 + bump,
                                      fontWeight: FontWeight.w700,
                                      color: accent,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ],
                      ),
                    ),

                    SizedBox(width: gap),

                    // Qty controls
                    Container(
                      padding: const EdgeInsets.all(2),
                      decoration: BoxDecoration(
                        color: isDark
                            ? AppColors.darkBg.withValues(alpha: 0.6)
                            : AppColors.lightBg,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: isDark
                              ? AppColors.darkBorder.withValues(alpha: 0.4)
                              : AppColors.lightBorder.withValues(alpha: 0.6),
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
                              cartItem.buffetSelection != null &&
                                      !cartItem
                                          .buffetSelection!
                                          .breakdown
                                          .isSimpleAdultOnly
                                  ? cartItem.buffetSelection!.primaryStepLabel
                                  : '${cartItem.qty}',
                              style: GoogleFonts.inter(
                                fontSize: qtySz,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          _QtyButton(
                            icon: Icons.add,
                            onTap: isSessionClosed ? null : onIncrement,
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
                      child: MoneyText(
                        '₹${cartItem.total.toStringAsFixed(0)}',
                        textAlign: TextAlign.right,
                        fit: true,
                        style: GoogleFonts.inter(
                          fontSize: amtSz,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
                if (hasNote) ...[
                  const SizedBox(height: 5),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(7),
                      border: Border.all(
                        color: accent.withValues(alpha: 0.35),
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.edit_note_rounded, size: 13, color: accent),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            cartItem.notes!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.inter(
                              fontSize: 11 + bump,
                              fontWeight: FontWeight.w600,
                              color: isDark ? Colors.white : AppColors.textDark,
                            ),
                          ),
                        ),
                        if (onClearNote != null)
                          InkWell(
                            onTap: onClearNote,
                            child: Icon(
                              Icons.close_rounded,
                              size: 13,
                              color: accent,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildCartItemImage(bool isDark, CartItem ci) {
    if (ci.isBuffet) {
      return Center(
        child: Icon(
          Icons.brunch_dining_rounded,
          size: 19,
          color: isDark ? AppColors.primaryAmber : AppColors.primaryOrange,
        ),
      );
    }
    // Prefer variant image, fallback to item image
    final url = ci.variant?.imageUrl ?? ci.item.imageUrl;
    const fallback = Center(
      child: Icon(Icons.fastfood_rounded, size: 18, color: Colors.grey),
    );
    return AppImage(
      url: url,
      width: 36,
      height: 36,
      memCacheWidth: 110,
      maxWidthDiskCache: 200,
      placeholder: (_) => Container(
        color: isDark
            ? Colors.white.withValues(alpha: 0.07)
            : Colors.black.withValues(alpha: 0.06),
      ),
      fallback: fallback,
    );
  }
}

class _QtyButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onTap;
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
          child: Icon(
            icon,
            size: sz,
            color: onTap == null ? Colors.grey.withValues(alpha: 0.45) : null,
          ),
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
              child: AppImage(
                url: imageUrl,
                height: 40,
                width: 40,
                memCacheWidth: 120,
                maxWidthDiskCache: 200,
                placeholder: (_) => Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: isDark
                        ? Colors.white.withValues(alpha: 0.07)
                        : Colors.black.withValues(alpha: 0.06),
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                fallback: const Icon(
                  Icons.fastfood_rounded,
                  size: 30,
                  color: AppColors.primaryAmber,
                ),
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
            MoneyText(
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
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: AppImage(
                    url: imageUrl,
                    memCacheWidth: 150,
                    maxWidthDiskCache: 240,
                    placeholder: (_) => Container(
                      color: isDark
                          ? Colors.white.withValues(alpha: 0.07)
                          : Colors.black.withValues(alpha: 0.06),
                    ),
                    fallback: const Icon(
                      Icons.fastfood_rounded,
                      color: Colors.grey,
                      size: 24,
                    ),
                  ),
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
                  MoneyText(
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
  final bool isSessionClosed;
  final String? closedSessionLabel;
  final bool isOutOfTime;
  final bool showAllDayTag;
  final bool isEnterTarget;
  final bool dense;
  final VoidCallback onTap;
  final VoidCallback? onClosedTap;
  final VoidCallback? onRemove;

  /// Fixed height of the text/controls area below the photo. Kept compact so
  /// more rows of items are visible at once on every screen size.
  static const double infoHeight = 74;

  const SimpleVariantTile({
    super.key,
    required this.name,
    required this.price,
    required this.foodType,
    this.imageUrl,
    this.cartCount = 0,
    this.isAvailable = true,
    this.isSessionClosed = false,
    this.closedSessionLabel,
    this.isOutOfTime = false,
    this.showAllDayTag = false,
    this.isEnterTarget = false,
    this.dense = false,
    required this.onTap,
    this.onClosedTap,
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
    final effectiveOpacity = isSessionClosed
        ? 0.78
        : (!isAvailable ? 0.45 : (isOutOfTime ? 0.75 : 1.0));
    final tapHandler = isSessionClosed
        ? onClosedTap
        : (isAvailable ? onTap : null);

    return Opacity(
      opacity: effectiveOpacity,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: isSessionClosed
              ? (isDark ? const Color(0xFF1F191C) : const Color(0xFFF6F2F0))
              : (isDark ? AppColors.darkCard : AppColors.lightSurface),
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(
            color: isSessionClosed && !isEnterTarget
                ? AppColors.error.withValues(alpha: 0.48)
                : ((inCart || isEnterTarget)
                    ? accent
                    : (isDark
                          ? AppColors.darkBorder.withValues(alpha: 0.5)
                          : AppColors.lightBorder.withValues(alpha: 0.7))),
            width: isSessionClosed
                ? 1.3
                : ((inCart || isEnterTarget) ? 1.6 : 1),
          ),
          boxShadow: [
            BoxShadow(
              color: (inCart || isEnterTarget) && !isSessionClosed
                  ? accent.withValues(alpha: 0.16)
                  : Colors.black.withValues(alpha: isDark ? 0.2 : 0.04),
              blurRadius: (inCart || isEnterTarget) && !isSessionClosed ? 12 : 5,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(radius - 1),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: tapHandler,
              splashColor: isSessionClosed
                  ? AppColors.error.withValues(alpha: 0.1)
                  : accent.withValues(alpha: 0.12),
              highlightColor: accent.withValues(alpha: 0.05),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: _buildPhoto(isDark, accent)),
                  SizedBox(
                    height: dense ? 64 : infoHeight,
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
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: isDark
              ? [const Color(0xFF2B2520), const Color(0xFF201C18)]
              : [const Color(0xFFFFE7CE), const Color(0xFFFFD8B2)],
        ),
      ),
      alignment: Alignment.center,
      child: Icon(
        Icons.restaurant_menu_rounded,
        color: accent.withValues(alpha: 0.55),
        size: 26,
      ),
    );
    final photo = AppImage(
      url: imageUrl,
      memCacheWidth: 400,
      maxWidthDiskCache: 600,
      placeholder: (_) => Container(color: placeholderColor),
      fallback: fallback,
    );
    return Stack(
      fit: StackFit.expand,
      children: [
        if (isSessionClosed)
          ColorFiltered(
            colorFilter: const ColorFilter.matrix([
              0.2126, 0.7152, 0.0722, 0, 0,
              0.2126, 0.7152, 0.0722, 0, 0,
              0.2126, 0.7152, 0.0722, 0, 0,
              0, 0, 0, 1, 0,
            ]),
            child: photo,
          )
        else
          photo,
        if (isSessionClosed)
          Container(color: Colors.black.withValues(alpha: 0.36)),
        Positioned(top: 6, left: 6, child: _buildFoodMark()),
        if (isSessionClosed)
          Center(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: const Color(0xFFB91C1C).withValues(alpha: 0.94),
                borderRadius: BorderRadius.circular(7),
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.6),
                  width: 1,
                ),
              ),
              child: Text(
                closedSessionLabel == null || closedSessionLabel!.isEmpty
                    ? 'CLOSED'
                    : 'CLOSED · ${closedSessionLabel!.toUpperCase()}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.inter(
                  fontSize: 9.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.4,
                  color: Colors.white,
                ),
              ),
            ),
          ),
        if (cartCount > 0 && !isSessionClosed)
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
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                ),
              ),
            ),
          ),
        if (isOutOfTime)
          Positioned(
            bottom: 6,
            left: 6,
            child: Tooltip(
              message: 'Outside its timing — still addable',
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                decoration: BoxDecoration(
                  color: const Color(0xFFFEF3C7).withValues(alpha: 0.95),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: const Color(0xFFFCD34D)),
                ),
                child: const Icon(
                  Icons.schedule_rounded,
                  size: 12,
                  color: Color(0xFF92400E),
                ),
              ),
            ),
          )
        else if (showAllDayTag)
          Positioned(
            bottom: 6,
            left: 6,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: const Color(0xFF0F0F14).withValues(alpha: 0.72),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                'All-Day',
                style: GoogleFonts.inter(
                  fontSize: 9.5,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                ),
              ),
            ),
          ),
        if (isEnterTarget && !isSessionClosed)
          Positioned(
            bottom: 6,
            right: 6,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: accent,
                borderRadius: BorderRadius.circular(6),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.25),
                    blurRadius: 4,
                  ),
                ],
              ),
              child: Text(
                '↵ Enter',
                style: GoogleFonts.jetBrainsMono(
                  fontSize: 9.5,
                  fontWeight: FontWeight.w700,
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
      padding: EdgeInsets.fromLTRB(dense ? 7 : 9, dense ? 6 : 7, dense ? 7 : 8, dense ? 6 : 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(
              name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.inter(
                fontSize: dense ? 11.5 : 12.5,
                fontWeight: FontWeight.w700,
                height: 1.22,
                decoration: isSessionClosed ? TextDecoration.lineThrough : null,
                color: isSessionClosed
                    ? (isDark ? AppColors.textWhiteMuted : AppColors.textDarkMuted)
                    : (isDark ? Colors.white : AppColors.textDark),
              ),
            ),
          ),
          Row(
            children: [
              Expanded(
                child: MoneyText(
                  '₹${price.toStringAsFixed(0)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  fit: true,
                  style: GoogleFonts.inter(
                    fontSize: dense ? 12.5 : 13.5,
                    fontWeight: FontWeight.w800,
                    color: isSessionClosed
                        ? (isDark
                              ? AppColors.textWhiteMuted
                              : AppColors.textDarkMuted)
                        : (isDark
                              ? AppColors.primaryAmber
                              : const Color(0xFFB23C00)),
                  ),
                ),
              ),
              if (cartCount > 0 && onRemove != null)
                _buildStepper(accent)
              else if (isSessionClosed)
                _buildLockedBadge()
              else
                _buildAddButton(accent),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildLockedBadge() {
    return Container(
      width: 28,
      height: 28,
      decoration: BoxDecoration(
        color: AppColors.error.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.error.withValues(alpha: 0.38)),
      ),
      child: const Icon(
        Icons.lock_outline_rounded,
        size: 15,
        color: AppColors.error,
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
        onTap: isAvailable && !isSessionClosed ? onTap : null,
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
            stepButton(
              Icons.add_rounded,
              (isAvailable && !isSessionClosed) ? onTap : null,
            ),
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
  final bool isSessionClosed;
  final String? closedSessionLabel;
  final bool isOutOfTime;
  final bool isEnterTarget;
  final VoidCallback onTap;
  final VoidCallback? onClosedTap;

  const CompactVariantTile({
    super.key,
    required this.name,
    required this.price,
    required this.foodType,
    this.cartCount = 0,
    this.isAvailable = true,
    this.isSessionClosed = false,
    this.closedSessionLabel,
    this.isOutOfTime = false,
    this.isEnterTarget = false,
    required this.onTap,
    this.onClosedTap,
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
      opacity: isSessionClosed
          ? 0.78
          : (!isAvailable ? 0.45 : (isOutOfTime ? 0.72 : 1)),
      child: InkWell(
        onTap: isSessionClosed ? onClosedTap : (isAvailable ? onTap : null),
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.fromLTRB(10, 6, 8, 6),
          decoration: BoxDecoration(
            color: isSessionClosed
                ? AppColors.error.withValues(alpha: isDark ? 0.12 : 0.06)
                : (inCart
                      ? accent.withValues(alpha: isDark ? 0.12 : 0.07)
                      : (isDark ? AppColors.darkCard : AppColors.lightCard)),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: isSessionClosed && !isEnterTarget
                  ? AppColors.error.withValues(alpha: 0.48)
                  : ((inCart || isEnterTarget)
                        ? accent
                        : (isDark
                              ? AppColors.darkBorder.withValues(alpha: 0.25)
                              : AppColors.lightBorder.withValues(alpha: 0.45))),
              width: isSessionClosed
                  ? 1.3
                  : ((inCart || isEnterTarget) ? 1.5 : 1),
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
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          height: 1.15,
                          decoration: isSessionClosed
                              ? TextDecoration.lineThrough
                              : null,
                          color: isSessionClosed
                              ? (isDark
                                    ? AppColors.textWhiteMuted
                                    : AppColors.textDarkMuted)
                              : (isDark
                                    ? AppColors.textWhite
                                    : AppColors.textDark),
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        MoneyText(
                          '₹${price.toStringAsFixed(0)}',
                          style: GoogleFonts.inter(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            color: isSessionClosed
                                ? (isDark
                                      ? AppColors.textWhiteMuted
                                      : AppColors.textDarkMuted)
                                : accent,
                          ),
                        ),
                        if (isSessionClosed) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 5,
                              vertical: 1,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.error.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(5),
                            ),
                            child: Text(
                              closedSessionLabel == null
                                  ? 'CLOSED'
                                  : 'CLOSED · $closedSessionLabel',
                              style: GoogleFonts.inter(
                                fontSize: 9,
                                fontWeight: FontWeight.w800,
                                color: AppColors.error,
                              ),
                            ),
                          ),
                        ] else if (isOutOfTime) ...[
                          const SizedBox(width: 5),
                          const Icon(
                            Icons.schedule_rounded,
                            size: 11,
                            color: AppColors.warning,
                          ),
                        ],
                        if (isEnterTarget && !isSessionClosed) ...[
                          const SizedBox(width: 6),
                          Text(
                            '↵ Enter',
                            style: GoogleFonts.jetBrainsMono(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: accent,
                            ),
                          ),
                        ],
                      ],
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
                  color: isSessionClosed
                      ? AppColors.error.withValues(alpha: 0.12)
                      : (inCart ? accent : accent.withValues(alpha: 0.12)),
                  borderRadius: BorderRadius.circular(9),
                ),
                alignment: Alignment.center,
                child: isSessionClosed
                    ? const Icon(
                        Icons.lock_outline_rounded,
                        size: 15,
                        color: AppColors.error,
                      )
                    : (inCart
                          ? Text(
                              '$cartCount',
                              style: GoogleFonts.inter(
                                fontSize: 13,
                                fontWeight: FontWeight.w800,
                                color: Colors.white,
                              ),
                            )
                          : Icon(Icons.add_rounded, size: 18, color: accent)),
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
