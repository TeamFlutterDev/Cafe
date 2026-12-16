import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../../models/inventory_models.dart';
import 'package:cafe/core/widgets/money_text.dart';

/// Design tokens & shared widgets for the Stock & Inventory Command Center,
/// matching `docs/web-view/stock_inventory_preview.html` (Cream Light + Obsidian Dark).
class StockTokens {
  StockTokens._(this.isDark);

  factory StockTokens.of(BuildContext context) =>
      StockTokens._(Theme.of(context).brightness == Brightness.dark);

  final bool isDark;

  // Surfaces
  Color get bg => isDark ? const Color(0xFF0C0D12) : const Color(0xFFF6F3EE);
  Color get surface =>
      isDark ? const Color(0xFF14161F) : const Color(0xFFFFFFFF);
  Color get soft =>
      isDark ? const Color(0xFF1C1F2B) : const Color(0xFFEFEAE2);
  Color get tint =>
      isDark ? const Color(0xFF231B14) : const Color(0xFFFFF7ED);
  Color get elevated =>
      isDark ? const Color(0xFF191C27) : const Color(0xFFFAF8F5);
  Color get border =>
      isDark ? const Color(0xFF272B3B) : const Color(0xFFE6DFD5);
  Color get borderStrong =>
      isDark ? const Color(0xFF373D54) : const Color(0xFFD4C9BA);

  // Typography colors
  Color get ink =>
      isDark ? const Color(0xFFF5F5F7) : const Color(0xFF1A1715);
  Color get muted =>
      isDark ? const Color(0xFF9FA4B8) : const Color(0xFF6C655E);
  Color get subtle =>
      isDark ? const Color(0xFF6A7088) : const Color(0xFF9E968D);

  // Brand
  Color get brand =>
      isDark ? const Color(0xFFFF8F00) : const Color(0xFFEA580C);
  Color get brand2 =>
      isDark ? const Color(0xFFF97316) : const Color(0xFFFF8F00);
  Color get brandSoft => isDark
      ? const Color(0xFFFF8F00).withValues(alpha: 0.14)
      : const Color(0xFFFFF0E5);
  Color get brandInk =>
      isDark ? const Color(0xFFFDBA74) : const Color(0xFF9A3412);
  Color get onBrand => isDark ? const Color(0xFF141210) : Colors.white;

  // Semantics
  Color get success =>
      isDark ? const Color(0xFF4ADE80) : const Color(0xFF15803D);
  Color get successBg => isDark
      ? const Color(0xFF4ADE80).withValues(alpha: 0.14)
      : const Color(0xFFDCFCE7);

  Color get info =>
      isDark ? const Color(0xFF38BDF8) : const Color(0xFF0284C7);
  Color get infoBg => isDark
      ? const Color(0xFF38BDF8).withValues(alpha: 0.14)
      : const Color(0xFFE0F2FE);

  Color get warning =>
      isDark ? const Color(0xFFFBBF24) : const Color(0xFFD97706);
  Color get warningBg => isDark
      ? const Color(0xFFFBBF24).withValues(alpha: 0.14)
      : const Color(0xFFFEF3C7);

  Color get danger =>
      isDark ? const Color(0xFFF87171) : const Color(0xFFDC2626);
  Color get dangerBg => isDark
      ? const Color(0xFFF87171).withValues(alpha: 0.14)
      : const Color(0xFFFEE2E2);

  Color get purple =>
      isDark ? const Color(0xFFA78BFA) : const Color(0xFF7C3AED);
  Color get purpleBg => isDark
      ? const Color(0xFFA78BFA).withValues(alpha: 0.15)
      : const Color(0xFFEDE9FE);

  // Typography styles
  TextStyle heading(
    double size, {
    FontWeight weight = FontWeight.w700,
    Color? color,
  }) => GoogleFonts.spaceGrotesk(
    fontSize: size,
    fontWeight: weight,
    letterSpacing: -0.35,
    color: color ?? ink,
  );

  TextStyle body(
    double size, {
    FontWeight weight = FontWeight.w500,
    Color? color,
    bool tabular = false,
  }) => GoogleFonts.inter(
    fontSize: size,
    fontWeight: weight,
    color: color ?? ink,
    fontFeatures: tabular ? const [FontFeature.tabularFigures()] : null,
  );

  TextStyle mono(
    double size, {
    FontWeight weight = FontWeight.w600,
    Color? color,
  }) => GoogleFonts.jetBrainsMono(
    fontSize: size,
    fontWeight: weight,
    color: color ?? ink,
    fontFeatures: const [FontFeature.tabularFigures()],
  );

  BoxDecoration cardDecoration({
    double radius = 18,
    Color? color,
    Color? borderColor,
  }) => BoxDecoration(
    color: color ?? surface,
    borderRadius: BorderRadius.circular(radius),
    border: Border.all(color: borderColor ?? border),
    boxShadow: [
      BoxShadow(
        color: Colors.black.withValues(alpha: isDark ? 0.28 : 0.04),
        blurRadius: 12,
        offset: const Offset(0, 3),
      ),
    ],
  );

  InputDecoration inputDecoration({
    String? label,
    String? hint,
    String? suffixText,
    Widget? prefixIcon,
  }) => InputDecoration(
    labelText: label,
    hintText: hint,
    suffixText: suffixText,
    prefixIcon: prefixIcon,
    isDense: true,
    filled: true,
    fillColor: elevated,
    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: BorderSide(color: border),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: BorderSide(color: border),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: BorderSide(color: brand, width: 1.5),
    ),
  );
}

// ── FORMATTING HELPERS ────────────────────────────────────────────────────────

String fmtStockNum(double n) {
  if (n.truncateToDouble() == n) {
    return _groupIndianDigits(n.toStringAsFixed(0));
  }
  final fixed = n.toStringAsFixed(2);
  final trimmed = fixed.replaceAll(RegExp(r'0+$'), '').replaceAll(RegExp(r'\.$'), '');
  final parts = trimmed.split('.');
  final intFormatted = _groupIndianDigits(parts[0].replaceFirst('-', ''));
  final sign = n < 0 ? '-' : '';
  return parts.length > 1 ? '$sign$intFormatted.${parts[1]}' : '$sign$intFormatted';
}

/// Plain numeric string without grouping commas, safe for TextEditingController
/// values parsed by `double.tryParse`.
String fmtRawInputNum(double n) {
  if (n.truncateToDouble() == n) return n.toStringAsFixed(0);
  return n
      .toStringAsFixed(3)
      .replaceAll(RegExp(r'0+$'), '')
      .replaceAll(RegExp(r'\.$'), '');
}

String fmtStockInr(num value, {int decimals = 0}) {
  final absVal = value.abs();
  final fixed = absVal.toStringAsFixed(decimals);
  final parts = fixed.split('.');
  final intFormatted = _groupIndianDigits(parts[0]);
  final sign = value < 0 ? '−' : '';
  if (decimals > 0 && parts.length > 1) {
    return '$sign₹$intFormatted.${parts[1]}';
  }
  return '$sign₹$intFormatted';
}

String _groupIndianDigits(String digits) {
  final neg = digits.startsWith('-');
  final raw = neg ? digits.substring(1) : digits;
  if (raw.length <= 3) return digits;
  final last3 = raw.substring(raw.length - 3);
  var rest = raw.substring(0, raw.length - 3);
  final groups = <String>[];
  while (rest.length > 2) {
    groups.insert(0, rest.substring(rest.length - 2));
    rest = rest.substring(0, rest.length - 2);
  }
  if (rest.isNotEmpty) groups.insert(0, rest);
  final joined = '${groups.join(',')},$last3';
  return neg ? '-$joined' : joined;
}

IconData categoryIcon(String category) {
  switch (category) {
    case 'Dairy':
      return Icons.water_drop_rounded;
    case 'Coffee & Tea':
      return Icons.coffee_rounded;
    case 'Syrups':
      return Icons.liquor_rounded;
    case 'Bakery':
      return Icons.bakery_dining_rounded;
    case 'Kitchen':
      return Icons.soup_kitchen_rounded;
    case 'Packaging':
      return Icons.takeout_dining_rounded;
    default:
      return Icons.inventory_2_rounded;
  }
}

Color categoryColor(StockTokens t, String category) {
  switch (category) {
    case 'Dairy':
      return t.info;
    case 'Coffee & Tea':
      return t.brand;
    case 'Syrups':
      return t.purple;
    case 'Bakery':
      return t.warning;
    case 'Kitchen':
      return t.success;
    case 'Packaging':
      return t.muted;
    default:
      return t.brand;
  }
}

// ── SHARED UI PRIMITIVES ──────────────────────────────────────────────────────

class StockPill extends StatelessWidget {
  const StockPill({
    super.key,
    required this.label,
    required this.color,
    required this.bgColor,
    this.mono = false,
  });

  final String label;
  final Color color;
  final Color bgColor;
  final bool mono;

  @override
  Widget build(BuildContext context) {
    final t = StockTokens.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(999),
      ),
      child: MoneyText(
        label,
        style: mono
            ? t.mono(10.5, weight: FontWeight.w700, color: color)
            : t.body(10.5, weight: FontWeight.w700, color: color),
      ),
    );
  }
}

enum StockBannerTone { info, warn, danger, ok }

class StockBanner extends StatelessWidget {
  const StockBanner({
    super.key,
    required this.tone,
    required this.message,
    this.action,
  });

  final StockBannerTone tone;
  final Widget message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final t = StockTokens.of(context);
    final (bg, borderColor) = switch (tone) {
      StockBannerTone.info => (t.infoBg, t.info.withValues(alpha: 0.3)),
      StockBannerTone.warn => (t.warningBg, t.warning.withValues(alpha: 0.35)),
      StockBannerTone.danger => (t.dangerBg, t.danger.withValues(alpha: 0.3)),
      StockBannerTone.ok => (t.successBg, t.success.withValues(alpha: 0.3)),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: borderColor),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(child: message),
          if (action != null) ...[const SizedBox(width: 12), action!],
        ],
      ),
    );
  }
}

/// Visual runway tank bar with vertical reorder threshold tick marker.
class StockTankBar extends StatelessWidget {
  const StockTankBar({
    super.key,
    required this.current,
    required this.reorder,
    required this.par,
    required this.health,
  });

  final double current;
  final double reorder;
  final double par;
  final StockHealth health;

  @override
  Widget build(BuildContext context) {
    final t = StockTokens.of(context);
    final safePar = par > 0 ? par : (reorder > 0 ? reorder * 2.5 : (current > 0 ? current : 1));
    final fillPct = (current / safePar).clamp(0.0, 1.0);
    final tickPct = (reorder / safePar).clamp(0.05, 0.95);
    final fillColor = switch (health) {
      StockHealth.critical => t.danger,
      StockHealth.low => t.warning,
      StockHealth.healthy => t.success,
    };

    return LayoutBuilder(
      builder: (context, c) {
        final w = c.maxWidth;
        return SizedBox(
          height: 14,
          child: Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.centerLeft,
            children: [
              Container(
                height: 8,
                width: w,
                decoration: BoxDecoration(
                  color: t.soft,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
              AnimatedContainer(
                duration: const Duration(milliseconds: 260),
                height: 8,
                width: w * fillPct,
                decoration: BoxDecoration(
                  color: fillColor,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
              if (reorder > 0)
                Positioned(
                  left: (w * tickPct) - 1,
                  top: 0,
                  bottom: 0,
                  child: Container(
                    width: 2,
                    decoration: BoxDecoration(
                      color: t.ink.withValues(alpha: 0.55),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

enum StockButtonVariant { primary, neutral, emerald, dangerSoft }

class StockButton extends StatelessWidget {
  const StockButton({
    super.key,
    required this.label,
    this.icon,
    required this.onPressed,
    this.variant = StockButtonVariant.neutral,
    this.compact = false,
  });

  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final StockButtonVariant variant;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final t = StockTokens.of(context);
    final padH = compact ? 10.0 : 14.0;
    final padV = compact ? 6.0 : 9.0;
    final fontSize = compact ? 11.5 : 12.5;
    final radius = BorderRadius.circular(compact ? 9 : 11);

    final (bg, fg, borderColor) = switch (variant) {
      StockButtonVariant.primary => (t.brand, t.onBrand, Colors.transparent),
      StockButtonVariant.emerald => (
        t.success,
        t.isDark ? const Color(0xFF052E16) : Colors.white,
        Colors.transparent,
      ),
      StockButtonVariant.dangerSoft => (t.dangerBg, t.danger, Colors.transparent),
      StockButtonVariant.neutral => (t.surface, t.ink, t.border),
    };

    return Material(
      color: onPressed == null ? bg.withValues(alpha: 0.5) : bg,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: BorderSide(color: borderColor),
      ),
      child: InkWell(
        onTap: onPressed,
        borderRadius: radius,
        child: Container(
          decoration: variant == StockButtonVariant.primary && onPressed != null
              ? BoxDecoration(
                  gradient: LinearGradient(colors: [t.brand, t.brand2]),
                  borderRadius: radius,
                  boxShadow: [
                    BoxShadow(
                      color: t.brand.withValues(alpha: 0.32),
                      blurRadius: 12,
                      offset: const Offset(0, 4),
                    ),
                  ],
                )
              : null,
          padding: EdgeInsets.symmetric(horizontal: padH, vertical: padV),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (icon != null) ...[
                Icon(icon, size: compact ? 14 : 16, color: fg),
                const SizedBox(width: 6),
              ],
              Flexible(
                child: Text(
                  label,
                  overflow: TextOverflow.ellipsis,
                  maxLines: 1,
                  style: t.body(fontSize, weight: FontWeight.w600, color: fg),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class StockCardHeader extends StatelessWidget {
  const StockCardHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.trailing,
  });

  final String title;
  final String? subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final t = StockTokens.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: t.border)),
      ),
      child: Wrap(
        spacing: 12,
        runSpacing: 8,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(title, style: t.body(15, weight: FontWeight.w700)),
              if (subtitle != null) ...[
                const SizedBox(height: 2),
                Text(subtitle!, style: t.body(12, color: t.muted)),
              ],
            ],
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}
